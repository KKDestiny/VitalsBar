import Foundation

enum Format {
    private static let units = ["B", "KB", "MB", "GB", "TB", "PB"]

    /// 字节数。内存默认 1024 进制（与活动监视器一致），磁盘/网络用 1000 进制（与访达一致）。
    static func bytes(_ value: Double, base: Double = 1000) -> String {
        guard value.isFinite, value > 0 else { return "0 B" }
        var v = value
        var idx = 0
        while v >= base && idx < units.count - 1 {
            v /= base
            idx += 1
        }
        if idx == 0 { return String(format: "%.0f B", v) }
        let digits = v >= 100 ? 0 : (v >= 10 ? 1 : 2)
        return String(format: "%.\(digits)f %@", v, units[idx])
    }

    static func memory(_ value: Double) -> String {
        bytes(value, base: 1024)
    }

    static func speed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond.isFinite, bytesPerSecond > 0 else { return "0 B/s" }
        var v = bytesPerSecond
        var idx = 0
        while v >= 1000 && idx < units.count - 1 {
            v /= 1000
            idx += 1
        }
        if idx == 0 { return String(format: "%.0f B/s", v) }
        let digits = v >= 10 ? 0 : 1
        return String(format: "%.\(digits)f %@/s", v, units[idx])
    }

    static func percent(_ fraction: Double, decimals: Int = 0) -> String {
        String(format: "%.\(decimals)f%%", max(0, min(1, fraction)) * 100)
    }

    /// 进程 CPU 占用按单核计，可超过 100%（与活动监视器一致）。
    static func cpuPercent(_ value: Double, decimals: Int = 1) -> String {
        guard value.isFinite, value > 0 else { return "0.0%" }
        return String(format: "%.\(decimals)f%%", value)
    }

    static func axisLabel(secondsAgo seconds: Int, window: Int) -> String {
        if seconds <= 0 { return "现在" }
        if window <= 120 { return "\(seconds)秒" }
        return "\(Int((Double(seconds) / 60).rounded()))分"
    }

    private static let clockSecondsFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private static let clockMinutesFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    /// 横轴时钟标签：15 分钟及以内显示到秒，1 小时窗口显示到分。
    static func clock(_ date: Date, window: Int) -> String {
        (window <= 900 ? clockSecondsFormatter : clockMinutesFormatter).string(from: date)
    }

    /// 悬停提示用的完整时间戳。
    static func timestamp(_ date: Date) -> String {
        clockSecondsFormatter.string(from: date)
    }
}
