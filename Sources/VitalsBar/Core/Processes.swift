import Foundation
import Darwin

struct ProcMeta {
    var path: String?
    var name: String
}

/// 当前用户进程的 CPU 时间与物理占用（增量）。root 进程受系统限制读不到，由 TopStream 补充。
struct LibprocReader {
    struct Result {
        var meta: [Int32: ProcMeta]
        var measured: [Int32: (cpu: Double, memory: Double)]
    }

    private var last: [Int32: (start: UInt64, time: UInt64)] = [:]
    private var meta: [Int32: ProcMeta] = [:]
    private var measured: [Int32: (Double, Double)] = [:]
    private var metaCache: [Int32: ProcMeta] = [:]
    private var lastMetaRefresh: TimeInterval = 0

    /// 丢弃 CPU 时间基线（暂停采集后重新开始、系统唤醒时调用）。
    mutating func reset() {
        last.removeAll(keepingCapacity: true)
    }

    mutating func sample(elapsed: TimeInterval) -> Result {
        sample(elapsed: elapsed, now: ProcessInfo.processInfo.systemUptime)
    }

    /// 进程路径很少变化，每 5 秒刷新一次；新出现的 pid 立即解析。
    mutating func sample(elapsed: TimeInterval, now: TimeInterval) -> Result {
        var pids = [pid_t](repeating: 0, count: 8192)
        let capacity = Int32(MemoryLayout<pid_t>.size * pids.count)
        let written = proc_listpids(UInt32(PROC_ALL_PIDS), 0, &pids, capacity)
        let count = written > 0 ? Int(written) / MemoryLayout<pid_t>.size : 0
        let hasBaseline = !last.isEmpty && elapsed > 0.05

        // 复用上一次的字典存储，避免每拍重新分配
        var meta = self.meta
        var measured = self.measured
        meta.removeAll(keepingCapacity: true)
        measured.removeAll(keepingCapacity: true)
        var next = self.last
        next.removeAll(keepingCapacity: true)
        meta.reserveCapacity(count)
        measured.reserveCapacity(count)
        next.reserveCapacity(count)

        let refreshMeta = now - lastMetaRefresh >= 5 || lastMetaRefresh == 0
        if refreshMeta { metaCache.removeAll(keepingCapacity: true) }
        defer { if refreshMeta { lastMetaRefresh = now } }
        for i in 0..<count {
            let pid = pids[i]
            guard pid >= 0 else { continue }
            let info: ProcMeta
            if refreshMeta || metaCache[pid] == nil {
                var pathBuf = [CChar](repeating: 0, count: 4096)
                let n = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
                let path: String? = n > 0 ? String(cString: pathBuf) : nil
                let name = pid == 0 ? "kernel_task" : (path.map { ($0 as NSString).lastPathComponent } ?? "#\(pid)")
                info = ProcMeta(path: path, name: name)
                metaCache[pid] = info
            } else {
                info = metaCache[pid]!
            }
            meta[pid] = info

            var ru = rusage_info_v2()
            let kr = withUnsafeMutablePointer(to: &ru) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                    proc_pid_rusage(pid, Int32(RUSAGE_INFO_V2), $0)
                }
            }
            guard kr == KERN_SUCCESS else { continue }
            let time = ru.ri_user_time + ru.ri_system_time
            if hasBaseline, let prev = last[pid], prev.start == ru.ri_proc_start_abstime {
                let delta = time > prev.time ? Double(time - prev.time) / 1e9 : 0
                measured[pid] = (delta / elapsed * 100, Double(ru.ri_phys_footprint))
            } else {
                measured[pid] = (0, Double(ru.ri_phys_footprint))
            }
            next[pid] = (ru.ri_proc_start_abstime, time)
        }
        last = next
        self.meta = meta
        self.measured = measured
        return Result(meta: meta, measured: measured)
    }
}

/// 把进程归并为"应用"：同一 .app 包内的所有 Helper 合并为一项，其余按可执行文件路径。
enum AppGroup {
    static func make(pid: Int32, path: String?, name: String, cache: inout [String: String]) -> (key: String, name: String, iconPath: String?) {
        guard let path, !path.isEmpty else { return ("pid:\(pid)", name, nil) }
        if let range = path.range(of: ".app/", options: .backwards) {
            let bundle = String(path[..<range.upperBound].dropLast())
            return (bundle, displayName(for: bundle, cache: &cache), bundle)
        }
        return (path, displayName(for: path, cache: &cache), path)
    }

    private static func displayName(for path: String, cache: inout [String: String]) -> String {
        if let cached = cache[path] { return cached }
        var name = FileManager.default.displayName(atPath: path)
        if name.hasSuffix(".app") { name = String(name.dropLast(4)) }
        cache[path] = name
        return name
    }
}
