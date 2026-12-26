import Foundation

/// 某一时刻的系统指标快照。
struct SystemSample: Equatable {
    var time = Date()
    var cpu = 0.0
    var cpuUser = 0.0
    var cpuSystem = 0.0
    var memTotal = 0.0
    var memUsed = 0.0
    var memCached = 0.0
    var memWired = 0.0
    var memCompressed = 0.0
    var diskTotal = 0.0
    var diskFree = 0.0
    var diskRead = 0.0
    var diskWrite = 0.0
    var netRx = 0.0
    var netTx = 0.0

    var memFraction: Double { memTotal > 0 ? memUsed / memTotal : 0 }
    var diskUsed: Double { max(0, diskTotal - diskFree) }
    var diskFraction: Double { diskTotal > 0 ? diskUsed / diskTotal : 0 }
}

/// 系统指标的时间序列（环形缓冲，按时间窗口截取）。
struct HistoryBuffer {
    private(set) var samples: [SystemSample] = []
    let capacity: Int

    init(capacity: Int) {
        self.capacity = capacity
    }

    mutating func append(_ sample: SystemSample) {
        samples.append(sample)
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }

    func window(seconds: TimeInterval, now: Date) -> ArraySlice<SystemSample> {
        let cutoff = now.addingTimeInterval(-seconds)
        if let index = samples.firstIndex(where: { $0.time >= cutoff }) {
            return samples[index...]
        }
        return samples[...]
    }
}
