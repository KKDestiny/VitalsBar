import SwiftUI

struct NetworkView: View {
    @ObservedObject var center: MetricsCenter
    @State private var showInactive = false

    var body: some View {
        let active = center.interfaces.filter(\.isActive)
        let inactive = center.interfaces.filter { !$0.isActive }
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 8) {
                if active.isEmpty {
                    Text("没有已连接的网络")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                }
                ForEach(active) { interface in
                    InterfaceCard(interface: interface, compact: false)
                }
                if !inactive.isEmpty {
                    DisclosureGroup(isExpanded: $showInactive) {
                        VStack(spacing: 6) {
                            ForEach(inactive) { interface in
                                InterfaceCard(interface: interface, compact: true)
                            }
                        }
                        .padding(.top, 6)
                    } label: {
                        Text("未连接的接口 (\(inactive.count))")
                            .font(Theme.font(11))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 4)
                }
            }
            .padding(14)
        }
    }
}

private struct InterfaceCard: View {
    let interface: NetworkInterface
    let compact: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: interface.kind.icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(interface.isActive ? Color.accentColor : Color.secondary)
                .frame(width: 20)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(interface.displayName)
                        .font(Theme.font(12, weight: .semibold))
                        .lineLimit(1)
                    Text(interface.name)
                        .font(Theme.font(9, mono: true))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                    if let service = interface.service, service != interface.displayName {
                        Text(service).font(Theme.font(9)).foregroundStyle(.tertiary).lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    if !compact { statusPill }
                }
                if compact {
                    HStack(spacing: 10) {
                        Text(interface.kind.title).font(Theme.font(9)).foregroundStyle(.tertiary)
                        if let mac = interface.mac {
                            Text(mac).font(Theme.font(10, mono: true)).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    if let ssid = interface.ssid {
                        KeyLine(label: "网络", value: ssid)
                    }
                    ForEach(interface.ipv4, id: \.self) { ip in
                        KeyLine(label: "IPv4", value: ip)
                    }
                    ForEach(Array(interface.ipv6.prefix(2).enumerated()), id: \.offset) { _, ip in
                        KeyLine(label: "IPv6", value: ip)
                    }
                    if interface.ipv6.count > 2 {
                        Text("另有 \(interface.ipv6.count - 2) 个 IPv6 地址")
                            .font(Theme.font(9))
                            .foregroundStyle(.tertiary)
                            .padding(.leading, 40)
                    }
                    if interface.kind != .wifi, let speed = interface.linkSpeed, speed > 0, interface.isActive {
                        KeyLine(label: "链路", value: "\(Int((speed / 1_000_000).rounded())) Mb/s")
                    }
                    if let mac = interface.mac {
                        KeyLine(label: "MAC", value: mac)
                    }
                    if let router = interface.router {
                        KeyLine(label: "网关", value: router)
                    }
                }
            }
            if !compact {
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.download)
                        Text(Format.speed(interface.rx)).font(Theme.font(11, weight: .semibold, mono: true))
                    }
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.up").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.upload)
                        Text(Format.speed(interface.tx)).font(Theme.font(11, weight: .semibold, mono: true))
                    }
                    Text("累计 ↓\(Format.bytes(Double(interface.rxTotal))) ↑\(Format.bytes(Double(interface.txTotal)))")
                        .font(Theme.font(9, mono: true))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
    }

    private var statusPill: some View {
        Text(interface.statusText)
            .font(Theme.font(9, weight: .medium))
            .foregroundStyle(interface.isActive ? Theme.download : Color.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(interface.isActive ? Theme.download.opacity(0.15) : Color.primary.opacity(0.06)))
    }
}
