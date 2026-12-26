import SwiftUI

struct OverviewView: View {
    @ObservedObject var center: MetricsCenter
    @ObservedObject var ui: PopoverState
    @ObservedObject var settings: Settings

    private static let sparkWindow: TimeInterval = 60

    private var s: SystemSample { center.current }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(spacing: 0) {
                MetricRow(
                    metric: .cpu,
                    title: "CPU",
                    detail: "用户 \(Format.percent(s.cpuUser)) · 系统 \(Format.percent(s.cpuSystem)) · \(center.coreCount) 核",
                    fraction: s.cpu,
                    barColor: Theme.levelColor(base: Theme.cpu, fraction: s.cpu, warning: 0.8, critical: 0.95),
                    selected: ui.chartMetric == .cpu,
                    sparkline: sparkline(.cpu)
                ) {
                    Text(Format.percent(s.cpu)).font(Theme.font(12, weight: .semibold, mono: true))
                } onSelect: { ui.chartMetric = .cpu }
                Divider().padding(.leading, 14)
                MetricRow(
                    metric: .memory,
                    title: "内存",
                    detail: "已用 \(Format.memory(s.memUsed)) / \(Format.memory(s.memTotal)) · 缓存 \(Format.memory(s.memCached))",
                    fraction: s.memFraction,
                    barColor: Theme.levelColor(base: Theme.memory, fraction: s.memFraction, warning: 0.9, critical: 0.97),
                    selected: ui.chartMetric == .memory,
                    sparkline: sparkline(.memory)
                ) {
                    Text(Format.percent(s.memFraction)).font(Theme.font(12, weight: .semibold, mono: true))
                } onSelect: { ui.chartMetric = .memory }
                Divider().padding(.leading, 14)
                MetricRow(
                    metric: .disk,
                    title: "磁盘",
                    detail: "已用 \(Format.bytes(s.diskUsed)) / \(Format.bytes(s.diskTotal)) · 读 \(Format.speed(s.diskRead)) · 写 \(Format.speed(s.diskWrite))",
                    fraction: s.diskFraction,
                    barColor: Theme.levelColor(base: Theme.disk, fraction: s.diskFraction, warning: 0.9, critical: 0.97),
                    selected: ui.chartMetric == .disk,
                    sparkline: sparkline(.disk)
                ) {
                    Text(Format.percent(s.diskFraction)).font(Theme.font(12, weight: .semibold, mono: true))
                } onSelect: { ui.chartMetric = .disk }
                Divider().padding(.leading, 14)
                MetricRow(
                    metric: .network,
                    title: "网络",
                    detail: networkDetail,
                    fraction: networkFraction,
                    barColor: Theme.download,
                    selected: ui.chartMetric == .network,
                    sparkline: sparkline(.network)
                ) {
                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.download)
                            Text(Format.speed(s.netRx)).font(Theme.font(11, weight: .semibold, mono: true))
                        }
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.upload)
                            Text(Format.speed(s.netTx)).font(Theme.font(11, weight: .semibold, mono: true))
                        }
                    }
                } onSelect: { ui.chartMetric = .network }
                Divider()
                chartSection
            }
        }
    }

    /// 网络行的进度条：当前速率相对最近 60 秒峰值
    private var networkFraction: Double {
        let w = center.history.window(seconds: Self.sparkWindow, now: s.time)
        let peak = max(w.map { max($0.netRx, $0.netTx) }.max() ?? 0, s.netRx, s.netTx)
        return peak > 0 ? max(s.netRx, s.netTx) / peak : 0
    }

    private var networkDetail: String {
        guard let primary = center.interfaces.first(where: { $0.isActive && $0.counted }) else {
            return "没有活动的网络连接"
        }
        let ip = primary.primaryIPv4 ?? primary.ipv6.first ?? ""
        return "\(primary.displayName) · \(primary.name) \(ip)"
    }

    // MARK: - 图表数据

    /// 右侧 60 秒迷你趋势图
    private func sparkline(_ metric: Metric) -> LineChart {
        let w = center.history.window(seconds: Self.sparkWindow, now: s.time)
        let (series, fixedMax, _) = chartData(for: metric, window: w)
        return LineChart(series: series, times: w.map(\.time), window: Self.sparkWindow, now: s.time,
                         fixedMax: fixedMax, axes: false, height: 28)
    }

    private func chartData(for metric: Metric, window: ArraySlice<SystemSample>) -> ([ChartSeries], Double?, (Double) -> String) {
        switch metric {
        case .cpu:
            return ([ChartSeries(values: window.map(\.cpu), color: Theme.cpu, label: "")], 1, ChartFormatter.fraction)
        case .memory:
            return ([ChartSeries(values: window.map(\.memFraction), color: Theme.memory, label: "")], 1, ChartFormatter.fraction)
        case .disk:
            return ([ChartSeries(values: window.map(\.diskRead), color: Theme.disk, label: "读取"),
                     ChartSeries(values: window.map(\.diskWrite), color: Theme.diskWrite, label: "写入")],
                    nil, ChartFormatter.bytesPerSecond)
        case .network:
            return ([ChartSeries(values: window.map(\.netRx), color: Theme.download, label: "下载"),
                     ChartSeries(values: window.map(\.netTx), color: Theme.upload, label: "上传")],
                    nil, ChartFormatter.bytesPerSecond)
        }
    }

    /// 横轴标签：按设置显示时钟时间或距现在的时长
    private func axisLabel(for date: Date) -> String {
        if settings.axisClock {
            return Format.clock(date, window: ui.range.rawValue)
        }
        let secondsAgo = Int(max(0, s.time.timeIntervalSince(date)).rounded())
        return Format.axisLabel(secondsAgo: secondsAgo, window: ui.range.rawValue)
    }

    private var chartSection: some View {
        let metric = ui.chartMetric
        let window = center.history.window(seconds: ui.range.seconds, now: s.time)
        let (series, fixedMax, formatter) = chartData(for: metric, window: window)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("历史趋势").font(Theme.font(12, weight: .semibold))
                Text(metric.title).font(Theme.font(12)).foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $ui.range) {
                    ForEach(ChartRange.allCases) { range in
                        Text(range.title).tag(range)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 176)
            }
            LineChart(series: series, times: window.map(\.time), window: ui.range.seconds, now: s.time,
                      fixedMax: fixedMax, valueLabel: formatter,
                      xAxisLabel: { date in axisLabel(for: date) }, height: 132)
            legend(series: series, formatter: formatter)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func legend(series: [ChartSeries], formatter: @escaping (Double) -> String) -> some View {
        HStack(spacing: 16) {
            ForEach(Array(series.enumerated()), id: \.offset) { _, s in
                let values = s.values.filter { $0.isFinite }
                let current = values.last ?? 0
                let average = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
                let peak = values.max() ?? 0
                HStack(spacing: 5) {
                    Circle().fill(s.color).frame(width: 6, height: 6)
                    if !s.label.isEmpty {
                        Text(s.label).foregroundStyle(.secondary)
                    }
                    if series.count == 1 {
                        Text("当前 \(formatter(current))").font(Theme.font(11, mono: true))
                        Text("平均 \(formatter(average)) · 峰值 \(formatter(peak))")
                            .font(Theme.font(10, mono: true))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("\(formatter(current))").font(Theme.font(11, mono: true))
                        Text("峰值 \(formatter(peak))")
                            .font(Theme.font(10, mono: true))
                            .foregroundStyle(.secondary)
                    }
                }
                .font(Theme.font(11))
            }
        }
    }
}

/// 概览里的一行：图标 + （标题/数值、明细、进度条）+ 右侧迷你趋势图，点击切换下方大图。
private struct MetricRow<Value: View>: View {
    let metric: Metric
    let title: String
    let detail: String
    var fraction: Double?
    var barColor: Color
    let selected: Bool
    let sparkline: LineChart
    @ViewBuilder let value: () -> Value
    let onSelect: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: metric.icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(metric.color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title).font(Theme.font(12, weight: .semibold))
                    Spacer(minLength: 8)
                    value()
                }
                Text(detail)
                    .font(Theme.font(10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let fraction {
                    ProgressBar(value: fraction, color: barColor).frame(height: 5)
                }
            }
            sparkline.frame(width: 76, height: 40)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(selected ? metric.color.opacity(0.10) : Color.clear)
        .contentShape(Rectangle())
        .onTapGesture(perform: onSelect)
    }
}
