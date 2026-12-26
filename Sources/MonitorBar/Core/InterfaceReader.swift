import Foundation
import Darwin
import SystemConfiguration

struct NetworkInterface: Identifiable {
    enum Kind {
        case wifi, ethernet, vpn, bridge, loopback, peer, other

        var icon: String {
            switch self {
            case .wifi: return "wifi"
            case .ethernet: return "network"
            case .vpn: return "lock.shield"
            case .bridge: return "rectangle.3.group"
            case .loopback: return "arrow.uturn.left"
            case .peer: return "antenna.radiowaves.left.and.right"
            case .other: return "questionmark.circle"
            }
        }

        var title: String {
            switch self {
            case .wifi: return "Wi-Fi"
            case .ethernet: return "以太网"
            case .vpn: return "VPN / 隧道"
            case .bridge: return "网桥"
            case .loopback: return "回环"
            case .peer: return "点对点链路"
            case .other: return "其他"
            }
        }

        static func from(name: String, type: String, ifType: UInt8) -> Kind {
            if type == "IEEE80211" { return .wifi }
            if type == "Bridge" || name.hasPrefix("bridge") { return .bridge }
            if name.hasPrefix("utun") || type == "VPN" || name.hasPrefix("ipsec") || name.hasPrefix("ppp") { return .vpn }
            if ifType == UInt8(IFT_LOOP) || name.hasPrefix("lo") { return .loopback }
            if name.hasPrefix("awdl") || name.hasPrefix("llw") { return .peer }
            if name.hasPrefix("en") || type == "Ethernet" { return .ethernet }
            return .other
        }
    }

    var id: String { name }

    var name: String            // BSD 名称，如 en0
    var displayName: String     // 系统设置里的名称，如 "Wi-Fi"
    var service: String?        // 网络服务名称
    var kind: Kind
    var isActive: Bool          // 已连接（运行中且有全局地址）
    var isUp: Bool
    var isRunning: Bool
    var counted: Bool           // 是否计入菜单栏总速率
    var ipv4: [String]
    var ipv6: [String]
    var mac: String?
    var ssid: String?
    var router: String?
    var linkSpeed: Double?      // bit/s
    var rx: Double              // B/s
    var tx: Double
    var rxTotal: UInt64
    var txTotal: UInt64

    var primaryIPv4: String? { ipv4.first }
    var statusText: String {
        if isActive { return "已连接" }
        return isUp ? "未连接" : "已停用"
    }
}

/// 网络接口详情：地址、MAC、系统名称、网关、Wi-Fi SSID。
final class InterfaceReader {
    private struct Addresses {
        var ipv4: [String] = []
        var ipv6: [String] = []
        var mac: String?
    }

    private var last: [String: (rx: UInt64, tx: UInt64)] = [:]
    private var names: [String: (display: String, type: String)] = [:]
    private var services: [String: String] = [:]
    private var routers: [String: String] = [:]
    private var wifiDetails: [String: (time: TimeInterval, ssid: String?, router: String?)] = [:]
    private var lastRefresh: TimeInterval = 0
    private var addressCache: [String: Addresses] = [:]
    private var lastAddressRefresh: TimeInterval = -1000
    private let store = SCDynamicStoreCreate(nil, "MonitorBar" as CFString, nil, nil)

    func reset() {
        last.removeAll()
    }

    func sample(counters: [SystemReader.InterfaceCounters], elapsed: TimeInterval, now: TimeInterval, details: Bool) -> [NetworkInterface] {
        // 地址（IP/MAC）基本不变，5 秒刷新一次
        if now - lastAddressRefresh >= 5 || addressCache.isEmpty {
            addressCache = readAddresses()
            lastAddressRefresh = now
        }
        var addresses = addressCache
        if details, now - lastRefresh > 10 {
            refreshDetails(names: counters.map(\.name))
            lastRefresh = now
        }
        var result: [NetworkInterface] = []
        for c in counters {
            let addr = addresses.removeValue(forKey: c.name)
            let type = names[c.name]?.type ?? ""
            let kind = NetworkInterface.Kind.from(name: c.name, type: type, ifType: c.type)
            let isUp = c.flags & UInt32(IFF_UP) != 0
            let isRunning = c.flags & UInt32(IFF_RUNNING) != 0
            let ipv4 = addr?.ipv4 ?? []
            let ipv6 = addr?.ipv6 ?? []
            let hasGlobalAddress = !ipv4.isEmpty || ipv6.contains { !$0.hasPrefix("fe80") }
            var rx: Double = 0
            var tx: Double = 0
            if elapsed > 0.05, let prev = last[c.name] {
                rx = c.rx >= prev.rx ? Double(c.rx - prev.rx) / elapsed : 0
                tx = c.tx >= prev.tx ? Double(c.tx - prev.tx) / elapsed : 0
            }
            last[c.name] = (c.rx, c.tx)
            var ssid: String?
            var router = routers[c.name]
            if details, kind == .wifi {
                let info = lookupWiFiDetails(c.name, now: now)
                ssid = info.ssid
                router = info.router ?? router
            }
            result.append(NetworkInterface(
                name: c.name,
                displayName: names[c.name]?.display ?? c.name,
                service: services[c.name],
                kind: kind,
                // 回环始终处于运行状态，不算“已连接的网络”
                isActive: isUp && isRunning && hasGlobalAddress && kind != .loopback,
                isUp: isUp,
                isRunning: isRunning,
                counted: SystemReader.isCounted(c),
                ipv4: ipv4,
                ipv6: ipv6,
                mac: addr?.mac,
                ssid: ssid,
                router: router,
                linkSpeed: c.linkSpeed > 0 ? Double(c.linkSpeed) : nil,
                rx: rx,
                tx: tx,
                rxTotal: c.rx,
                txTotal: c.tx
            ))
        }
        return result.sorted { a, b in
            if a.isActive != b.isActive { return a.isActive }
            if a.isUp != b.isUp { return a.isUp }
            return a.name < b.name
        }
    }

    // MARK: - 地址

    private func readAddresses() -> [String: Addresses] {
        var result: [String: Addresses] = [:]
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return result }
        defer { freeifaddrs(list) }
        var cursor = list
        while let p = cursor {
            let ifa = p.pointee
            cursor = ifa.ifa_next
            guard let raw = ifa.ifa_addr else { continue }
            let name = String(cString: ifa.ifa_name)
            switch Int32(raw.pointee.sa_family) {
            case AF_INET:
                if let text = Self.describe(raw) {
                    result[name, default: Addresses()].ipv4.append(text)
                }
            case AF_INET6:
                if let text = Self.describe(raw), !text.hasPrefix("fe80") || result[name, default: Addresses()].ipv6.count < 1 {
                    result[name, default: Addresses()].ipv6.append(text)
                }
            case AF_LINK:
                // sockaddr_dl 是变长结构，sdl_data 实际长度随接口名变化，必须从原始指针读取
                raw.withMemoryRebound(to: sockaddr_dl.self, capacity: 1) { ptr in
                    let dl = ptr.pointee
                    guard Int(dl.sdl_alen) == 6 else { return }
                    let dataOffset = MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data) ?? MemoryLayout<sockaddr_dl>.size - 12
                    let macOffset = dataOffset + Int(dl.sdl_nlen)
                    guard macOffset + 6 <= Int(dl.sdl_len) else { return }
                    var bytes = [UInt8]()
                    for i in 0..<6 {
                        bytes.append(UnsafeRawPointer(ptr).load(fromByteOffset: macOffset + i, as: UInt8.self))
                    }
                    result[name, default: Addresses()].mac = bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
                }
            default:
                continue
            }
        }
        return result
    }

    /// 直接把 `getifaddrs` 的原始指针交给 `getnameinfo`。
    /// 不能按值拷贝成通用 `sockaddr`（16 字节）：IPv6 的 `sockaddr_in6` 是 28 字节，
    /// 值拷贝会截断后 12 字节，导致 `getnameinfo` 越界读取栈内存（F-01）。
    private static func describe(_ raw: UnsafePointer<sockaddr>) -> String? {
        let family = Int32(raw.pointee.sa_family)
        let expected: Int
        switch family {
        case AF_INET: expected = MemoryLayout<sockaddr_in>.size
        case AF_INET6: expected = MemoryLayout<sockaddr_in6>.size
        default: return nil
        }
        // 长度未覆盖对应地址族结构时不做解析，防止异常 sa_len 引发越界
        guard Int(raw.pointee.sa_len) >= expected else { return nil }
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let rc = getnameinfo(raw, socklen_t(raw.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
        return rc == 0 ? String(cString: host) : nil
    }

    // MARK: - 名称 / 网关 / SSID

    private func refreshDetails(names list: [String]) {
        names.removeAll()
        services.removeAll()
        if let interfaces = SCNetworkInterfaceCopyAll() as? [SCNetworkInterface] {
            for iface in interfaces {
                guard let bsd = SCNetworkInterfaceGetBSDName(iface) as String? else { continue }
                let display = (SCNetworkInterfaceGetLocalizedDisplayName(iface) as String?) ?? bsd
                let type = (SCNetworkInterfaceGetInterfaceType(iface) as String?) ?? ""
                names[bsd] = (display, type)
            }
        }
        if let prefs = SCPreferencesCreate(nil, "MonitorBar" as CFString, nil),
           let set = SCNetworkSetCopyCurrent(prefs), let list = SCNetworkSetCopyServices(set) as? [SCNetworkService] {
            for service in list {
                guard let iface = SCNetworkServiceGetInterface(service),
                      let bsd = SCNetworkInterfaceGetBSDName(iface) as String?,
                      let name = SCNetworkServiceGetName(service) as String? else { continue }
                services[bsd] = name
            }
        }
        routers.removeAll()
        for name in list where store != nil {
            let key = "State:/Network/Interface/\(name)/IPv4" as CFString
            if let dict = SCDynamicStoreCopyValue(store, key) as? [String: Any] {
                if let router = dict["Router"] as? String { routers[name] = router }
            }
        }
    }

    /// SSID 在 macOS 14+ 需要"精确位置"权限才能通过 SCDynamicStore 读取，ipconfig 仍可直接拿到；每接口 10 秒缓存一次。
    private func lookupWiFiDetails(_ name: String, now: TimeInterval) -> (ssid: String?, router: String?) {
        if let cached = wifiDetails[name], now - cached.time < 10 { return (cached.ssid, cached.router) }
        var ssid: String?
        var router: String?
        if let output = Shell.run("/usr/sbin/ipconfig", ["getsummary", name], timeout: 2) {
            for line in output.split(separator: "\n") {
                let parts = line.components(separatedBy: " : ")
                guard parts.count == 2 else { continue }
                let key = parts[0].trimmingCharacters(in: .whitespaces)
                let value = parts[1].trimmingCharacters(in: .whitespaces)
                if key == "SSID" { ssid = value }
                if key == "Router" { router = value }
            }
        }
        wifiDetails[name] = (now, ssid, router)
        return (ssid, router)
    }
}
