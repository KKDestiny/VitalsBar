import Foundation

/// 基于 `nettop` 的每进程网络流量（累计值差分成速率）。
/// -t external 排除回环与 AWDL 等内部链路，与菜单栏总速率口径一致。
final class NetTopReader {
    private var last: [Int32: (rx: UInt64, tx: UInt64)] = [:]
    private var lastTime: TimeInterval?

    func reset() {
        last.removeAll()
        lastTime = nil
    }

    /// 返回各 pid 的下载/上传速率（字节/秒）。首次调用或 reset 后没有基线，返回空。
    func sample(now: TimeInterval, allowDelta: Bool) -> [Int32: (rx: Double, tx: Double)] {
        guard let output = Shell.run("/usr/bin/nettop", ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out", "-t", "external"]) else {
            return [:]
        }
        var current: [Int32: (rx: UInt64, tx: UInt64)] = [:]
        for line in output.split(separator: "\n") {
            let parts = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 3, let dot = parts[0].lastIndex(of: "."),
                  let pid = Int32(parts[0][parts[0].index(after: dot)...]),
                  let rx = UInt64(parts[1]), let tx = UInt64(parts[2]) else { continue }
            current[pid] = (rx, tx)
        }
        var rates: [Int32: (rx: Double, tx: Double)] = [:]
        if allowDelta, let lastTime, now > lastTime {
            let dt = now - lastTime
            for (pid, cur) in current {
                guard let prev = last[pid] else { continue }
                // 计数器回退说明进程重启，按 0 处理
                let drx = cur.rx >= prev.rx ? Double(cur.rx - prev.rx) / dt : 0
                let dtx = cur.tx >= prev.tx ? Double(cur.tx - prev.tx) / dt : 0
                rates[pid] = (drx, dtx)
            }
        }
        last = current
        lastTime = now
        return rates
    }
}
