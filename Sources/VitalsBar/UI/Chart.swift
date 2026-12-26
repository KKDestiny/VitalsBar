import SwiftUI

struct ChartSeries {
    var values: [Double]
    var color: Color
    var label: String
}

/// 轻量折线图（Canvas 绘制）。`axes == false` 时作为迷你趋势图使用。
struct LineChart: View {
    var series: [ChartSeries]
    var times: [Date]
    var window: TimeInterval
    var now: Date
    var fixedMax: Double?
    var valueLabel: (Double) -> String = { _ in "" }
    var axes: Bool = true
    var height: CGFloat = 130

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
        .frame(height: height)
    }

    // MARK: - 绘制

    private func draw(_ ctx: inout GraphicsContext, size: CGSize) {
        let plot = axes
            ? CGRect(x: 0, y: 6, width: size.width - 44, height: size.height - 6 - 14)
            : CGRect(x: 0, y: 1, width: size.width, height: size.height - 2)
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
                        let label = Format.axisLabel(secondsAgo: Int((window * (1 - fraction)).rounded()), window: Int(window))
            ctx.draw(Text(label).font(Theme.font(9)).foregroundColor(.secondary),
                     at: CGPoint(x: x, y: plot.maxY + 6),
                     anchor: i == 0 ? .leading : (i == ticks ? .trailing : .center))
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
