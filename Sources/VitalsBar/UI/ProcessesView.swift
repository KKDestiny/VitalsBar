import SwiftUI

struct ProcessesView: View {
    @ObservedObject var center: MetricsCenter
    @ObservedObject var ui: PopoverState

    private static let limit = 10

    var body: some View {
        let sorted = center.apps.sorted(by: Self.sortOrder(ui.processSort))
        let top = Array(sorted.prefix(Self.limit))
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $ui.processSort) {
                    ForEach(ProcessSort.allCases) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 176)
                Spacer()
                Text("共 \(center.processCount) 个进程")
                    .font(Theme.font(10))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            Divider()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(Array(top.enumerated()), id: \.element.id) { index, app in
                        ProcessRow(rank: index + 1, app: app, sort: ui.processSort,
                                   maxValue: top.first.map { Self.value(of: $0, by: ui.processSort) } ?? 0)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
        }
    }

    private static func value(of app: MetricsCenter.AppUsage, by sort: ProcessSort) -> Double {
        switch sort {
        case .memory: return app.memory
        case .cpu: return app.cpu
        case .network: return app.netTotal
        }
    }

    private static func sortOrder(_ sort: ProcessSort) -> (MetricsCenter.AppUsage, MetricsCenter.AppUsage) -> Bool {
        { a, b in value(of: a, by: sort) > value(of: b, by: sort) }
    }
}

private struct ProcessRow: View {
    let rank: Int
    let app: MetricsCenter.AppUsage
    let sort: ProcessSort
    let maxValue: Double

    private var value: Double {
        switch sort {
        case .memory: return app.memory
        case .cpu: return app.cpu
        case .network: return app.netTotal
        }
    }

    private var primaryText: String {
        switch sort {
        case .memory: return Format.memory(app.memory)
        case .cpu: return Format.cpuPercent(app.cpu)
        case .network: return "↓ \(Format.speed(app.netRx))"
        }
    }

    private var secondaryText: String {
        switch sort {
        case .memory: return Format.cpuPercent(app.cpu)
        case .cpu: return Format.memory(app.memory)
        case .network: return "↑ \(Format.speed(app.netTx))"
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.accentColor.opacity(0.10))
                    .frame(width: maxValue > 0 ? max(8, geo.size.width * CGFloat(min(1, value / maxValue))) : 0)
                HStack(spacing: 8) {
                    Text("\(rank)")
                        .font(Theme.font(11, mono: true))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    AppIcon(path: app.iconPath, size: 20)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(app.name)
                            .font(Theme.font(12))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if app.pidCount > 1 {
                            Text("\(app.pidCount) 个进程").font(Theme.font(9)).foregroundStyle(.tertiary)
                        }
                    }
                    Spacer(minLength: 8)
                    Text(secondaryText)
                        .font(Theme.font(10, mono: true))
                        .foregroundStyle(.secondary)
                    Text(primaryText)
                        .font(Theme.font(12, weight: .semibold, mono: true))
                }
                .padding(.horizontal, 8)
            }
            .frame(height: 38)
        }
        .frame(height: 38)
        .help(app.iconPath ?? app.name)
    }
}
