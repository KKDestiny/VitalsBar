import Foundation
import Darwin
import IOKit

struct CpuUsage {
    var total = 0.0
    var user = 0.0
    var system = 0.0
}

struct MemoryUsage {
    var total = 0.0
    var used = 0.0
    var free = 0.0
    var cached = 0.0
    var wired = 0.0
    var compressed = 0.0
}

struct DiskUsage {
    var total = 0.0
    var free = 0.0
    var read = 0.0
    var write = 0.0
}

/// 系统级指标的增量读取器，只在采样队列上使用。
struct SystemReader {
    struct InterfaceCounters {
        var name: String
        var type: UInt8
        var flags: UInt32
        var rx: UInt64
        var tx: UInt64
        var linkSpeed: UInt64
    }

    /// 不计入总流量的接口：回环、AirDrop/Continuity 内部链路、隧道占位符等
    static let excludedPrefixes = ["lo", "awdl", "llw", "gif", "stf", "anpi"]

    private let host = mach_host_self()
    private var pageSize: Double = 16384
    private var lastCpu: (UInt64, UInt64, UInt64, UInt64)?
    private var lastNet: [String: (rx: UInt64, tx: UInt64)] = [:]
    private var lastDisk: [UInt64: (read: UInt64, write: UInt64)] = [:]
    let totalMemory: Double
    let coreCount: Int

    init() {
        var size: vm_size_t = 0
        if host_page_size(host, &size) == KERN_SUCCESS, size > 0 {
            pageSize = Double(size)
        }
        totalMemory = Double(ProcessInfo.processInfo.physicalMemory)
        coreCount = ProcessInfo.processInfo.activeProcessorCount
    }

    mutating func cpu() -> CpuUsage {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return CpuUsage() }
        let t = info.cpu_ticks
        let current = (UInt64(max(0, t.0)), UInt64(max(0, t.1)), UInt64(max(0, t.2)), UInt64(max(0, t.3)))
        defer { lastCpu = current }
        guard let last = lastCpu else { return CpuUsage() }
        let user = current.0 > last.0 ? current.0 - last.0 : 0
        let system = current.1 > last.1 ? current.1 - last.1 : 0
        let idle = current.2 > last.2 ? current.2 - last.2 : 0
        let nice = current.3 > last.3 ? current.3 - last.3 : 0
        let total = Double(user + system + idle + nice)
        guard total > 0 else { return CpuUsage() }
        return CpuUsage(total: Double(user + system + nice) / total, user: Double(user) / total, system: Double(system) / total)
    }

    func memory() -> MemoryUsage {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(host, HOST_VM_INFO64, $0, &count)
            }
        }
        guard kr == KERN_SUCCESS else { return MemoryUsage() }
        let free = Double(vm.free_count) * pageSize
        let active = Double(vm.active_count) * pageSize
        let inactive = Double(vm.inactive_count) * pageSize
        let speculative = Double(vm.speculative_count) * pageSize
        let wired = Double(vm.wire_count) * pageSize
        let compressed = Double(vm.compressor_page_count) * pageSize
        let fileBacked = Double(vm.external_page_count) * pageSize
        // 与活动监视器"已使用内存"口径一致：匿名页 + 联动内存 + 已压缩（扣除文件缓存）
        let used = min(max(active + inactive + wired + compressed - fileBacked, 0), totalMemory)
        return MemoryUsage(total: totalMemory, used: used, free: free, cached: fileBacked + free + speculative, wired: wired, compressed: compressed)
    }

    mutating func disk(elapsed: TimeInterval) -> DiskUsage {
        var usage = DiskUsage()
        if let capacity = Self.diskCapacity() {
            usage.total = capacity.total
            usage.free = capacity.free
        }
        let counters = Self.diskIoCounters()
        defer { lastDisk = counters }
        if elapsed > 0.05, !lastDisk.isEmpty {
            var read: Double = 0
            var write: Double = 0
            for (id, cur) in counters {
                guard let prev = lastDisk[id] else { continue }
                read += cur.read >= prev.read ? Double(cur.read - prev.read) : 0
                write += cur.write >= prev.write ? Double(cur.write - prev.write) : 0
            }
            usage.read = read / elapsed
            usage.write = write / elapsed
        }
        return usage
    }

    /// 网络总速率：累加所有"运行中"且非内部链路接口的字节增量。
    mutating func network(elapsed: TimeInterval, counters: [InterfaceCounters]) -> (rx: Double, tx: Double) {
        var current: [String: (rx: UInt64, tx: UInt64)] = [:]
        for c in counters { current[c.name] = (c.rx, c.tx) }
        defer { lastNet = current }
        guard elapsed > 0.05, !lastNet.isEmpty else { return (0, 0) }
        var rx: Double = 0
        var tx: Double = 0
        for c in counters where Self.isCounted(c) {
            guard let prev = lastNet[c.name] else { continue }
            rx += c.rx >= prev.rx ? Double(c.rx - prev.rx) : 0
            tx += c.tx >= prev.tx ? Double(c.tx - prev.tx) : 0
        }
        return (rx / elapsed, tx / elapsed)
    }

    static func isCounted(_ c: InterfaceCounters) -> Bool {
        let isUp = c.flags & UInt32(IFF_UP) != 0
        let isRunning = c.flags & UInt32(IFF_RUNNING) != 0
        guard isUp, isRunning, c.type != UInt8(IFT_LOOP) else { return false }
        return !excludedPrefixes.contains { c.name.hasPrefix($0) }
    }

    // MARK: - 无状态读取

    /// statfs 几乎零开销；URL.resourceValues 每次要 3ms（走 XPC）。
    static func diskCapacity() -> (total: Double, free: Double)? {
        var st = statfs()
        guard statfs("/", &st) == 0, st.f_blocks > 0 else { return nil }
        let blockSize = Double(st.f_bsize)
        return (Double(st.f_blocks) * blockSize, Double(st.f_bavail) * blockSize)
    }

    /// 所有块存储驱动器的累计读写字节数，按 IOKit 注册表 ID 区分。
    static func diskIoCounters() -> [UInt64: (read: UInt64, write: UInt64)] {
        var result: [UInt64: (read: UInt64, write: UInt64)] = [:]
        var iterator: io_iterator_t = 0
        let kr = IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOBlockStorageDriver"), &iterator)
        guard kr == KERN_SUCCESS else { return result }
        defer { IOObjectRelease(iterator) }
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            var id: UInt64 = 0
            guard IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS,
                  let props = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            else { continue }
            let read = (props["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
            let write = (props["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
            result[id] = (read, write)
        }
        return result
    }

    /// 通过 NET_RT_IFLIST2 读取所有接口的 64 位收发计数（getifaddrs 的 if_data 只有 32 位，会在 4GB 处回绕）。
    static func interfaceCounters() -> [InterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
        var len: size_t = 0
        guard sysctl(&mib, u_int(mib.count), nil, &len, nil, 0) == 0, len > 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: len)
        guard sysctl(&mib, u_int(mib.count), &buf, &len, nil, 0) == 0 else { return [] }
        var result: [InterfaceCounters] = []
        buf.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<if_msghdr>.size <= len {
                let hdr = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr.self)
                let msgLen = Int(hdr.ifm_msglen)
                guard msgLen > 0, offset + msgLen <= len else { break }
                if Int32(hdr.ifm_type) == RTM_IFINFO2, msgLen >= MemoryLayout<if_msghdr2>.size {
                    let h2 = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    let data = h2.ifm_data
                    var nameBuf = [CChar](repeating: 0, count: Int(IFNAMSIZ) + 1)
                    if_indextoname(UInt32(hdr.ifm_index), &nameBuf)
                    result.append(InterfaceCounters(name: String(cString: nameBuf), type: data.ifi_type,
                                                    flags: UInt32(bitPattern: hdr.ifm_flags),
                                                    rx: data.ifi_ibytes, tx: data.ifi_obytes, linkSpeed: data.ifi_baudrate))
                }
                offset += msgLen
            }
        }
        return result
    }
}
