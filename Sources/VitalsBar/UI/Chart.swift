import SwiftUI

struct ChartSeries {
    var values: [Double]
    var color: Color
    var label: String
}

/// 轻量折线图（Canvas 绘制）。`axes == false` 时作为迷你趋势图使用。
/// 带坐标轴时支持鼠标悬停：显示十字线、数据点、时间戳与各序列数值。
struct LineChart: View {
    var series: [ChartSeries]
    var times: [Date]
    var window: TimeInterval
    var now: Date
    var fixedMax: Double?
    var valueLabel: (Double) -> String = { _ in "" }
    /// 横轴标签格式化（传入该刻度对应的时间）
    var xAxisLabel: (Date) -> String = { _ in "" }
    var axes: Bool = true
    var height: CGFloat = 130
    /// 预览 / 测试用：无鼠标时强制在横轴该比例位置显示悬停提示
    var debugHoverFraction: CGFloat?

    @State private var hoverPoint: CGPoint?

    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                draw(&context, size: size)
            }
            .contentShape(Rectangle())
            .onContinuousHover(coordinateSpace: .local) { phase in
                guard axes else { return }
                switch phase {
                case .active(let location):
                    hoverPoint = location
                case .ended:
                    hoverPoint = nil
                }
            }
        }
        .frame(height: height)
    }

    // MARK: - 绘制

    private func plotRect(for size: CGSize) -> CGRect {
        axes
            ? CGRect(x: 0, y: 6, width: size.width - 44, height: size.height - 6 - 14)
            : CGRect(x: 0, y: 1, width: size.width, height: size.height - 2)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        let plot = plotRect(for: size)
        let cutoff = now.addingTimeInterval(-window)
        var start = times.count
        for (i, t) in times.enumerated() where t >= cutoff {
            start = i
            break
        }
        var maxValue: Double = 0
        for s in series where start < s.values.count {
            for v in s.values[start...] where v.isFinite { maxValue = max(maxValue, v) }
        }
        let top = fixedMax ?? Self.niceCeil(maxValue * 1.15)
        guard top > 0, plot.width > 0, plot.height > 0 else {
            if axes {
                ctx.draw(Text("正在收集数据…").font(Theme.font(11)).foregroundColor(.secondary),
                         at: CGPoint(x: size.width / 2, y: size.height / 2), anchor: .center)
            }
            return
        }
        if axes {
            drawAxes(&ctx, plot: plot, top: top)
        }
        let count = min(times.count, series.map(\.values.count).min() ?? 0)
        let spacing = window / Double(max(1, count - start))
        let gap = max(5, spacing * 3)
        for s in series {
            let points = Self.points(values: s.values, times: times, from: start, count: count,
                                      now: now, window: window, plot: plot, top: top, gap: gap)
            drawSegments(&ctx, points: points, plot: plot, color: s.color, dot: axes)
        }
        let point: CGPoint? = hoverPoint ?? debugHoverFraction.map {
            CGPoint(x: plot.minX + plot.width * $0, y: plot.midY)
        }
        if axes, let point, let info = hoverInfo(at: point, size: size, plot: plot, start: start, count: count) {
            drawHover(&ctx, size: size, plot: plot, top: top, count: count, info: info)
        }
    }

    private func drawAxes(_ ctx: inout GraphicsContext, plot: CGRect, top: Double) {
        for i in 0...3 {
            let fraction = Double(i) / 3
            let y = plot.maxY - plot.height * fraction
            var line = Path()
            line.move(to: CGPoint(x: plot.minX, y: y))
            line.addLine(to: CGPoint(x: plot.maxX, y: y))
            ctx.stroke(line, with: .color(Color.primary.opacity(0.08)), lineWidth: 1)
            ctx.draw(Text(valueLabel(top * fraction)).font(Theme.font(9)).foregroundColor(.secondary),
                     at: CGPoint(x: plot.maxX + 6, y: y), anchor: .leading)
        }
        let ticks = 4
        for i in 0...ticks {
            let fraction = Double(i) / Double(ticks)
            let x = plot.minX + plot.width * fraction
            let date = now.addingTimeInterval(-window * (1 - fraction))
            ctx.draw(Text(xAxisLabel(date)).font(Theme.font(9)).foregroundColor(.secondary),
                     at: CGPoint(x: x, y: plot.maxY + 6),
                     anchor: i == 0 ? .leading : (i == ticks ? .trailing : .center))
        }
    }

    // MARK: - 悬停

    private struct HoverInfo {
        var index: Int
        var x: CGFloat
    }

    /// 根据鼠标位置找到最近的数据点（横轴按时间映射）。
    private func hoverInfo(at point: CGPoint, size: CGSize, plot: CGRect, start: Int, count: Int) -> HoverInfo? {
        guard axes, start < count, count <= times.count, point.x >= plot.minX - 1, point.x <= plot.maxX + 1,
              point.y >= 0, point.y <= size.height else { return nil }
        let clampedX = min(max(point.x, plot.minX), plot.maxX)
        let fraction = Double((clampedX - plot.minX) / plot.width)
        let target = now.addingTimeInterval(-window * Double(1 - fraction))
        var best = start
        var bestDistance = abs(times[start].timeIntervalSince(target))
        if start + 1 < count {
            for i in (start + 1)..<count {
                let distance = abs(times[i].timeIntervalSince(target))
                if distance < bestDistance {
                    best = i
                    bestDistance = distance
                }
            }
        }
        let x = plot.minX + plot.width * CGFloat(1 - now.timeIntervalSince(times[best]) / window)
        return HoverInfo(index: best, x: x)
    }

    private func drawHover(_ ctx: inout GraphicsContext, size: CGSize, plot: CGRect, top: Double,
                           count: Int, info: HoverInfo) {
        guard info.index < count, info.index < times.count else { return }
        // 十字线
        var line = Path()
        line.move(to: CGPoint(x: info.x, y: plot.minY))
        line.addLine(to: CGPoint(x: info.x, y: plot.maxY))
        ctx.stroke(line, with: .color(Color.primary.opacity(0.35)),
                   style: StrokeStyle(lineWidth: 1, dash: [3, 3]))

        // 数据点与提示行
        var rows: [(color: Color, text: String)] = []
        for s in series where info.index < s.values.count {
            let value = s.values[info.index]
            guard value.isFinite else { continue }
            let y = plot.maxY - plot.height * CGFloat(max(0, min(top, value)) / top)
            ctx.fill(Path(ellipseIn: CGRect(x: info.x - 3, y: y - 3, width: 6, height: 6)), with: .color(s.color))
            let valueText = valueLabel(value)
            rows.append((s.color, s.label.isEmpty ? valueText : "\(s.label) \(valueText)"))
        }
        guard !rows.isEmpty else { return }

        // 提示框内容测量
        let header = ctx.resolve(Text(Format.timestamp(times[info.index]))
            .font(Theme.font(10, weight: .semibold, mono: true))
            .foregroundColor(.primary))
        let headerSize = header.measure(in: CGSize(width: 400, height: 60))
        let resolvedRows: [(Color, GraphicsContext.ResolvedText, CGSize)] = rows.map { row in
            let resolved = ctx.resolve(Text(row.text)
                .font(Theme.font(10, weight: .medium, mono: true))
                .foregroundColor(.primary))
            return (row.color, resolved, resolved.measure(in: CGSize(width: 400, height: 60)))
        }
        let padding: CGFloat = 8
        let rowHeight: CGFloat = 14
        let dotSpace: CGFloat = 9
        let contentWidth = max(headerSize.width, resolvedRows.map { dotSpace + $0.2.width }.max() ?? 0)
        let boxWidth = ceil(contentWidth + padding * 2)
        let boxHeight = ceil(padding * 2 + headerSize.height + CGFloat(resolvedRows.count) * rowHeight + 1)

        // 提示框位置：优先在十字线右侧，贴边时翻到左侧
        var boxX = info.x + 10
        if boxX + boxWidth > size.width - 4 { boxX = info.x - 10 - boxWidth }
        boxX = max(4, min(boxX, size.width - boxWidth - 4))
        let boxY = plot.minY + 2
        let boxRect = CGRect(x: boxX, y: boxY, width: boxWidth, height: boxHeight)
        let background = Color(nsColor: Theme.adaptiveNS(light: 0xFFFFFF, dark: 0x2A2A2E))
        ctx.fill(Path(roundedRect: boxRect, cornerRadius: 6), with: .color(background.opacity(0.97)))
        ctx.stroke(Path(roundedRect: boxRect, cornerRadius: 6), with: .color(Color.primary.opacity(0.18)), lineWidth: 1)

        ctx.draw(header, at: CGPoint(x: boxX + padding, y: boxY + padding), anchor: .topLeading)
        var y = boxY + padding + headerSize.height + 1
        for (color, resolved, _) in resolvedRows {
            let dotY = y + (rowHeight - 6) / 2
            ctx.fill(Path(ellipseIn: CGRect(x: boxX + padding, y: dotY, width: 6, height: 6)), with: .color(color))
            ctx.draw(resolved, at: CGPoint(x: boxX + padding + dotSpace, y: y), anchor: .topLeading)
            y += rowHeight
        }
    }

    /// 把时间序列转成画布坐标。点数多于像素时按像素列聚合为 min/max 包络；采样间断处以 NaN 断开。
    private static func points(values: [Double], times: [Date], from start: Int, count: Int,
                                now: Date, window: TimeInterval, plot: CGRect, top: Double, gap: TimeInterval) -> [CGPoint] {
        guard start < count else { return [] }
        func x(_ i: Int) -> CGFloat {
            plot.minX + plot.width * CGFloat(1 - now.timeIntervalSince(times[i]) / window)
        }
        func y(_ v: Double) -> CGFloat {
            plot.maxY - plot.height * CGFloat(max(0, min(top, v)) / top)
        }
        let nan = CGPoint(x: CGFloat.nan, y: CGFloat.nan)
        var result: [CGPoint] = []
        let pointsPerPixel = Double(count - start) / Double(max(plot.width, 1))
        if pointsPerPixel <= 2 {
            for i in start..<count {
                if i > start, times[i].timeIntervalSince(times[i - 1]) > gap { result.append(nan) }
                result.append(CGPoint(x: x(i), y: y(values[i])))
            }
        } else {
            var i = start
            var previousEnd: Int?
            while i < count {
                let columnX = x(i)
                let columnStart = i
                var lo = values[i]
                var hi = values[i]
                while i < count, x(i) - columnX < 1 {
                    lo = min(lo, values[i])
                    hi = max(hi, values[i])
                    i += 1
                }
                if let prev = previousEnd, times[columnStart].timeIntervalSince(times[prev]) > gap { result.append(nan) }
                previousEnd = i - 1
                result.append(CGPoint(x: columnX, y: y(hi)))
                if hi - lo > 0 { result.append(CGPoint(x: columnX, y: y(lo))) }
            }
        }
        return result
    }

    private func drawSegments(_ ctx: inout GraphicsContext, points: [CGPoint], plot: CGRect, color: Color, dot: Bool) {
        var segment: [CGPoint] = []
        func flushSegment() {
            drawSegment(&ctx, points: segment, plot: plot, color: color)
            segment.removeAll()
        }
        for p in points {
            if p.x.isNaN { flushSegment() } else { segment.append(p) }
        }
        flushSegment()
        if dot, points.count >= 2, let last = points.last(where: { !$0.x.isNaN }) {
            ctx.fill(Path(ellipseIn: CGRect(x: last.x - 2.5, y: last.y - 2.5, width: 5, height: 5)), with: .color(color))
        }
    }

    private func drawSegment(_ ctx: inout GraphicsContext, points: [CGPoint], plot: CGRect, color: Color) {
        guard points.count >= 2, let first = points.first, let last = points.last else { return }
        var line = Path()
        line.move(to: first)
        for p in points.dropFirst() { line.addLine(to: p) }
        var fill = line
        fill.addLine(to: CGPoint(x: last.x, y: plot.maxY))
        fill.addLine(to: CGPoint(x: first.x, y: plot.maxY))
        fill.closeSubpath()
        ctx.fill(fill, with: .linearGradient(
            Gradient(colors: [color.opacity(0.25), color.opacity(0.01)]),
            startPoint: CGPoint(x: 0, y: plot.minY),
            endPoint: CGPoint(x: 0, y: plot.maxY)
        ))
        ctx.stroke(line, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
    }

    static func niceCeil(_ value: Double) -> Double {
        guard value > 0, value.isFinite else { return 0 }
        let base = pow(10, floor(log10(value)))
        let fraction = value / base
        let nice: Double = fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10
        return nice * base
    }
}

enum ChartFormatter {
    /// 数值为 0...1 的占比
    static let fraction: (Double) -> String = { Format.percent($0) }
    static let bytesPerSecond: (Double) -> String = { Format.speed($0) }
}
