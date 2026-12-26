import Foundation
import Darwin

struct TopSample {
    var cpu: Double
    var memory: Double
    var name: String
}

/// 以流式方式运行 `top -l 0`，补充 root/其他用户进程的 CPU 与内存（libproc 读不到的部分）。
/// top 每次采样约消耗 100ms+ CPU，因此只在面板打开期间运行。
final class TopStream {
    private var process: Process?
    private var pipe: Pipe?
    private let queue = DispatchQueue(label: "monitorbar.top", qos: .utility)
    private var buffer = Data()
    private var pending: [Int32: (cpu: Double?, memory: Double, name: String)] = [:]
    private var sampleIndex = 0
    /// 子进程 pid：应用排行里过滤掉它，避免自己的辅助进程上榜
    private(set) var childPID: Int32?
    var onSample: (([Int32: TopSample]) -> Void)?

    private static let maxPID: Int32 = 999_999
    private static let maxCPU = Double(ProcessInfo.processInfo.activeProcessorCount) * 100
    private static let maxMemory = Double(ProcessInfo.processInfo.physicalMemory) * 2
    private static let maxNameLength = 128

    func start() {
        stop()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/top")
        p.arguments = ["-l", "0", "-s", "2", "-stats", "pid,cpu,mem,command"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "C"
        env["LANG"] = "C"
        env["TERM"] = "dumb"
        p.environment = env
        do {
            try p.run()
        } catch {
            return
        }
        process = p
        childPID = p.processIdentifier
        self.pipe = pipe
        sampleIndex = 0
        buffer.removeAll()
        pending.removeAll()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            self?.queue.async { self?.consume(data) }
        }
    }

    func stop() {
        pipe?.fileHandleForReading.readabilityHandler = nil
        if let process, process.isRunning {
            process.terminate()
            // 宽限 1 秒后仍未退出则 SIGKILL，避免异常情况下残留子进程
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1) {
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
        process = nil
        childPID = nil
        pipe = nil
    }

    private func consume(_ data: Data) {
        guard !data.isEmpty else { return }
        buffer.append(data)
        while let index = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[buffer.startIndex..<index], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...index)
            handleLine(line)
        }
        if buffer.count > 1_048_576 { buffer.removeAll() }
    }

    private func handleLine(_ line: String) {
        // 样本头必须完整匹配 top 的列头，避免进程命令行里伪造的 "PID..." 行触发提前 flush
        if line.hasPrefix("PID"), line.contains("%CPU"), line.contains("MEM"), line.contains("COMMAND") {
            flush()
            sampleIndex += 1
            return
        }
        // 行格式: <pid> <%cpu> <mem> <command...>
        let tokens = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard tokens.count >= 4,
              let pid = Int32(tokens[0]), (0...Self.maxPID).contains(pid),
              let cpu = Double(tokens[1]), cpu.isFinite, cpu >= 0, cpu <= Self.maxCPU,
              let mem = Self.parseMemory(tokens[2]), mem.isFinite, mem >= 0, mem <= Self.maxMemory else { return }
        let name = Self.sanitize(tokens[3...].joined(separator: " "))
        // top 的第一个样本 %CPU 无效，只取内存
        pending[pid] = (sampleIndex == 0 ? nil : cpu, mem, name)
    }

    private func flush() {
        guard !pending.isEmpty else { return }
        var sample: [Int32: TopSample] = [:]
        for (pid, row) in pending {
            sample[pid] = TopSample(cpu: row.cpu ?? 0, memory: row.memory, name: row.name)
        }
        pending.removeAll()
        onSample?(sample)
    }

    /// 去掉控制字符并截断超长名称（进程名/命令行可能被同用户进程控制）。
    static func sanitize(_ text: String, limit: Int = TopStream.maxNameLength) -> String {
        var result = ""
        for scalar in text.unicodeScalars {
            guard scalar.value >= 0x20, scalar.value != 0x7F else { continue }
            result.unicodeScalars.append(scalar)
            if result.unicodeScalars.count >= limit { break }
        }
        return result
    }

    /// "853M-", "2462M+", "816K", "1.2G" → 字节数（top 使用 1024 进制）
    static func parseMemory(_ text: String) -> Double? {
        var number = ""
        var unit: Character = "B"
        for ch in text {
            if ch.isNumber || ch == "." {
                number.append(ch)
            } else if "KMGT".contains(ch) {
                unit = ch
            }
        }
        guard let value = Double(number) else { return nil }
        let multiplier: Double
        switch unit {
        case "K": multiplier = 1024
        case "M": multiplier = 1_048_576
        case "G": multiplier = 1_073_741_824
        case "T": multiplier = 1_099_511_627_776
        default: multiplier = 1
        }
        return value * multiplier
    }
}
