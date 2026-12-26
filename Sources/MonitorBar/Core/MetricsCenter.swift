import Foundation
import Combine

/// 采样中心：在后台串行队列上定时读取全部指标，再发布到主线程。
final class MetricsCenter: ObservableObject {
    struct AppUsage: Identifiable {
        let id: String
        let name: String
        let iconPath: String?
        var pidCount = 0
        var cpu = 0.0          // %，单核口径
        var memory = 0.0       // 字节
        var netRx = 0.0        // B/s
        var netTx = 0.0
        var netTotal: Double { netRx + netTx }
    }

    @Published private(set) var current = SystemSample()
    @Published private(set) var history = HistoryBuffer(capacity: 4000)
    @Published private(set) var interfaces: [NetworkInterface] = []
    @Published private(set) var apps: [AppUsage] = []
    @Published private(set) var processCount = 0

    let settings: Settings
    let coreCount: Int

    private let queue = DispatchQueue(label: "monitorbar.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var reader = SystemReader()
    private var libproc = LibprocReader()
    private let netTop = NetTopReader()
    private let interfaceReader = InterfaceReader()
    private let topStream = TopStream()
    private var lastTick: TimeInterval = 0
    private var lastNetTop: TimeInterval = 0
    private var netRates: [Int32: (rx: Double, tx: Double)] = [:]
    private var topData: [Int32: TopSample] = [:]
    private var meta: [Int32: ProcMeta] = [:]
    private var measured: [Int32: (cpu: Double, memory: Double)] = [:]
    private var nameCache: [String: String] = [:]
    private var popoverVisible = false
    private var cancellables = Set<AnyCancellable>()

    init(settings: Settings) {
        self.settings = settings
        coreCount = reader.coreCount
        topStream.onSample = { [weak self] sample in
            self?.queue.async { [weak self] in
                guard let self else { return }
                self.topData = sample
                DispatchQueue.main.async { self.apps = self.buildApps() }
            }
        }
        settings.$refreshInterval
            .dropFirst()
            .sink { [weak self] _ in self?.restart() }
            .store(in: &cancellables)
        queue.async { [self] in
            // 预热基线，避免首秒显示 0
            _ = reader.cpu()
            _ = reader.disk(elapsed: 0)
            let counters = SystemReader.interfaceCounters()
            _ = reader.network(elapsed: 0, counters: counters)
            // 预热进程名 / 图标路径缓存，避免首次打开面板时卡顿
            let warm = libproc.sample(elapsed: 0, now: ProcessInfo.processInfo.systemUptime)
            meta = warm.meta
            measured = warm.measured
            _ = buildApps()
            meta.removeAll()
            measured.removeAll()
            libproc.reset()
            startTimer()
        }
    }

    deinit {
        timer?.cancel()
        topStream.stop()
    }

    func setPopoverVisible(_ visible: Bool) {
        queue.async { [self] in
            popoverVisible = visible
            if visible {
                // 面板打开才开始采集进程明细和逐进程网速，并丢弃旧基线
                libproc.reset()
                netTop.reset()
                lastNetTop = 0
                topStream.start()
            } else {
                topStream.stop()
                topData.removeAll()
                netRates.removeAll()
                meta.removeAll()
                measured.removeAll()
                libproc.reset()
                netTop.reset()
            }
        }
    }

    /// 系统唤醒后调用：丢弃基线，避免跨睡眠的异常差分。
    func resetBaselines() {
        queue.async { [self] in
            lastTick = 0
            lastNetTop = 0
            netRates.removeAll()
            netTop.reset()
            libproc.reset()
            interfaceReader.reset()
        }
    }

    func shutdown() {
        queue.async { [self] in
            timer?.cancel()
            timer = nil
            topStream.stop()
        }
    }

    // MARK: - 采样循环

    private func restart() {
        queue.async { [self] in
            timer?.cancel()
            startTimer()
        }
    }

    private func startTimer() {
        let interval = settings.refreshInterval
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(50))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private static let trace = ProcessInfo.processInfo.environment["MONITORBAR_TRACE"] != nil

    /// 开发诊断：`MONITORBAR_TRACE=1` 时把每个采样阶段耗时（ms）打到 stderr。
    private static func mark(_ label: String, _ start: DispatchTime) {
        guard trace else { return }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
        fputs(String(format: "trace %-8@ %.1fms\n", label as NSString, ms), stderr)
    }

    private func tick() {
        let t0 = DispatchTime.now()
        let now = ProcessInfo.processInfo.systemUptime
        var elapsed = lastTick > 0 ? now - lastTick : 0
        lastTick = now
        // 计时器间隔远超预期说明刚从睡眠唤醒，放弃这次差分
        if elapsed > settings.refreshInterval * 4 {
            elapsed = 0
            netTop.reset()
            interfaceReader.reset()
        }

        let cpu = reader.cpu()
        let mem = reader.memory()
        let disk = reader.disk(elapsed: elapsed)
        let counters = SystemReader.interfaceCounters()
        let net = reader.network(elapsed: elapsed, counters: counters)
        Self.mark("system", t0)
        let t1 = DispatchTime.now()

        var sample = SystemSample()
        sample.cpu = cpu.total
        sample.cpuUser = cpu.user
        sample.cpuSystem = cpu.system
        sample.memTotal = mem.total
        sample.memUsed = mem.used
        sample.memCached = mem.cached
        sample.memWired = mem.wired
        sample.memCompressed = mem.compressed
        sample.diskTotal = disk.total
        sample.diskFree = disk.free
        sample.diskRead = disk.read
        sample.diskWrite = disk.write
        sample.netRx = net.rx
        sample.netTx = net.tx

        // 进程明细与逐进程网速只在面板打开期间采集（关闭时只需系统级指标）
        var apps: [AppUsage] = []
        var procCount = 0
        if popoverVisible {
            let proc = libproc.sample(elapsed: elapsed, now: now)
            Self.mark("libproc", t1)
            meta = proc.meta
            measured = proc.measured

            // nettop 每 2 秒采一次，减少子进程开销
            if now - lastNetTop >= 2 {
                netRates = netTop.sample(now: now, allowDelta: true)
                lastNetTop = now
            }
            Self.mark("nettop", t1)
            apps = buildApps()
            procCount = meta.count
        }
        let t3 = DispatchTime.now()
        let interfaces = interfaceReader.sample(counters: counters, elapsed: elapsed, now: now, details: popoverVisible)
        Self.mark("ifaces", t3)

        DispatchQueue.main.async { [self] in
            current = sample
            history.append(sample)
            self.interfaces = interfaces
            self.apps = apps
            processCount = procCount
        }
    }

    private func buildApps() -> [AppUsage] {
        var map: [String: AppUsage] = [:]
        let helperPID = topStream.childPID
        func merge(pid: Int32, path: String?, name: String, cpu: Double, memory: Double) {
            // 过滤掉为补充 root 进程数据而临时启动的 top 子进程
            if pid == helperPID { return }
            let group = AppGroup.make(pid: pid, path: path, name: name, cache: &nameCache)
            var usage = map[group.key] ?? AppUsage(id: group.key, name: group.name, iconPath: group.iconPath)
            usage.pidCount += 1
            usage.cpu += cpu
            usage.memory += memory
            if let rate = netRates[pid] {
                usage.netRx += rate.rx
                usage.netTx += rate.tx
            }
            map[group.key] = usage
        }
        for (pid, info) in meta {
            if let m = measured[pid] {
                merge(pid: pid, path: info.path, name: info.name, cpu: m.cpu, memory: m.memory)
            } else if let t = topData[pid] {
                merge(pid: pid, path: info.path, name: info.name, cpu: t.cpu, memory: t.memory)
            } else {
                merge(pid: pid, path: info.path, name: info.name, cpu: 0, memory: 0)
            }
        }
        // 只出现在 top 或 nettop 输出里的进程（例如采样间隙新启动的进程）
        for (pid, t) in topData where meta[pid] == nil {
            merge(pid: pid, path: nil, name: t.name, cpu: t.cpu, memory: t.memory)
        }
        for pid in netRates.keys where meta[pid] == nil && topData[pid] == nil {
            merge(pid: pid, path: nil, name: "#\(pid)", cpu: 0, memory: 0)
        }
        return Array(map.values)
    }
}
