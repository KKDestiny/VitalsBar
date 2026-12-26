import AppKit
import CoreText

/// 菜单栏视图（纯 AppKit / CoreGraphics 自绘）。
/// 菜单栏每秒刷新且会在多块屏幕上各绘制一份：
/// - 不用 NSHostingView + SwiftUI（布局与显示列表更新每拍约 20ms CPU）
/// - 图标预栅格化为 2x CGImage 缓存（SF Symbol 每次实时绘制要走向量字形栅格化）
/// - 文字用 CoreText CTLine 直接绘制（NSString.draw 每次都会重建排版引擎）
final class MenuBarView: NSView {
    static let barWidth: CGFloat = 34
    static let percentWidth: CGFloat = 30
    static let networkWidth: CGFloat = 54
    static let itemSpacing: CGFloat = 8
    static let padding: CGFloat = 6
    private static let iconWidth: CGFloat = 12
    private static let barGap: CGFloat = 4
    private static let arrowWidth: CGFloat = 8
    private static let arrowGap: CGFloat = 3
    private static let networkGroupGap: CGFloat = 6

    var onClick: (() -> Void)?
    var onRightClick: ((NSPoint, NSView) -> Void)?

    private struct Flags {
        var cpu: Bool
        var memory: Bool
        var disk: Bool
        var network: Bool
        var percent: Bool
    }

    private var sample = SystemSample()
    private var flags = Flags(cpu: true, memory: true, disk: true, network: true, percent: true)
    private var isOpenHighlighted = false
    private var isPressed = false

    // MARK: - 宽度

    private static func barItemWidth(percent: Bool) -> CGFloat {
        iconWidth + barGap + barWidth + (percent ? barGap + percentWidth : 0)
    }

    private static var networkItemWidth: CGFloat {
        2 * (arrowWidth + arrowGap + networkWidth) + networkGroupGap
    }

    /// 宽度按配置直接算出，避免状态栏随数值文本抖动。
    static func width(for settings: Settings) -> CGFloat {
        var items: [CGFloat] = []
        if settings.showCPU { items.append(barItemWidth(percent: settings.showPercent)) }
        if settings.showMemory { items.append(barItemWidth(percent: settings.showPercent)) }
        if settings.showDisk { items.append(barItemWidth(percent: settings.showPercent)) }
        if settings.showNetwork { items.append(networkItemWidth) }
        if items.isEmpty { return 16 + padding * 2 }   // 全部隐藏时仍保留可点击的图标
        let content = items.reduce(0, +) + CGFloat(max(0, items.count - 1)) * itemSpacing
        return content + padding * 2
    }

    // MARK: - 更新

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("MonitorBar — 点击查看详情")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(sample: SystemSample, settings: Settings, highlighted: Bool) {
        self.sample = sample
        flags = Flags(cpu: settings.showCPU, memory: settings.showMemory, disk: settings.showDisk,
                      network: settings.showNetwork, percent: settings.showPercent)
        isOpenHighlighted = highlighted
        // 自绘视图没有子元素，把当前数值汇总到 accessibility label 里（VoiceOver / 自动化可读）
        var parts: [String] = []
        if flags.cpu { parts.append("CPU \(Format.percent(sample.cpu))") }
        if flags.memory { parts.append("内存 \(Format.percent(sample.memFraction))") }
        if flags.disk { parts.append("磁盘 \(Format.percent(sample.diskFraction))") }
        if flags.network { parts.append("下行 \(Format.speed(sample.netRx)) 上行 \(Format.speed(sample.netTx))") }
        setAccessibilityLabel(parts.isEmpty ? "MonitorBar" : parts.joined(separator: "，"))
        needsDisplay = true
    }

    // MARK: - 交互

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        isPressed = false
        needsDisplay = true
        if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick?()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?(convert(event.locationInWindow, from: nil), self)
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?()
        return true
    }

    override func accessibilityPerformShowMenu() -> Bool {
        onRightClick?(NSPoint(x: bounds.midX, y: bounds.midY), self)
        return true
    }

    // MARK: - 绘制

    override func draw(_ dirtyRect: NSRect) {
        // 动态颜色（labelColor、主题色）按当前外观解析
        effectiveAppearance.performAsCurrentDrawingAppearance {
            drawContent()
        }
    }

    private func drawContent() {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let midY = bounds.midY
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        if isOpenHighlighted || isPressed {
            ctx.setFillColor(NSColor.labelColor.withAlphaComponent(0.14).cgColor)
            let rect = bounds.insetBy(dx: 0, dy: 2)
            ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 5, cornerHeight: 5, transform: nil))
            ctx.fillPath()
        }
        var x = Self.padding
        var drewAny = false
        if flags.cpu {
            drawBar(.cpu, fraction: sample.cpu, warning: 0.8, critical: 0.95, x: &x, midY: midY, ctx: ctx, dark: dark)
            drewAny = true
        }
        if flags.memory {
            drawBar(.memory, fraction: sample.memFraction, warning: 0.9, critical: 0.97, x: &x, midY: midY, ctx: ctx, dark: dark)
            drewAny = true
        }
        if flags.disk {
            drawBar(.disk, fraction: sample.diskFraction, warning: 0.9, critical: 0.97, x: &x, midY: midY, ctx: ctx, dark: dark)
            drewAny = true
        }
        if flags.network {
            drawNetwork(x: &x, midY: midY, ctx: ctx, dark: dark)
            drewAny = true
        }
        if !drewAny, let icon = Self.icon("gauge", size: 12, weight: .semibold, color: .secondaryLabelColor, dark: dark) {
            let w = min(CGFloat(icon.width) / 2, 16), h = min(CGFloat(icon.height) / 2, 14)
            ctx.draw(icon, in: CGRect(x: (bounds.width - w) / 2, y: midY - h / 2, width: w, height: h))
        }
    }

    private func drawBar(_ metric: Metric, fraction: Double, warning: Double, critical: Double,
                         x: inout CGFloat, midY: CGFloat, ctx: CGContext, dark: Bool) {
        let symbolName: String
        switch metric {
        case .cpu: symbolName = "cpu"
        case .memory: symbolName = "memorychip"
        case .disk: symbolName = "internaldrive"
        default: symbolName = "gauge"
        }
        if let icon = Self.icon(symbolName, size: 10, weight: .semibold, color: .secondaryLabelColor, dark: dark) {
            drawSymbol(icon, slotWidth: Self.iconWidth, midY: midY, x: x, ctx: ctx)
        }
        let barX = x + Self.iconWidth + Self.barGap
        let track = CGRect(x: barX, y: midY - 2.5, width: Self.barWidth, height: 5)
        ctx.setFillColor(NSColor.labelColor.withAlphaComponent(0.18).cgColor)
        ctx.addPath(CGPath(roundedRect: track, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        ctx.fillPath()
        let clamped = min(max(fraction, 0), 1)
        let fill = CGRect(x: barX, y: midY - 2.5, width: max(4, Self.barWidth * clamped), height: 5)
        ctx.setFillColor(barColor(metric: metric, fraction: fraction, warning: warning, critical: critical).cgColor)
        ctx.addPath(CGPath(roundedRect: fill, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
        ctx.fillPath()
        if flags.percent {
            drawText(Format.percent(fraction), x: barX + Self.barWidth + Self.barGap, width: Self.percentWidth,
                     midY: midY, ctx: ctx)
        }
        x += Self.barItemWidth(percent: flags.percent) + Self.itemSpacing
    }

    private func drawNetwork(x: inout CGFloat, midY: CGFloat, ctx: CGContext, dark: Bool) {
        drawNetworkGroup("arrow.down", color: Theme.downloadNS, text: Format.speed(sample.netRx), x: x, midY: midY, ctx: ctx, dark: dark)
        let secondX = x + Self.arrowWidth + Self.arrowGap + Self.networkWidth + Self.networkGroupGap
        drawNetworkGroup("arrow.up", color: Theme.uploadNS, text: Format.speed(sample.netTx), x: secondX, midY: midY, ctx: ctx, dark: dark)
        x += Self.networkItemWidth + Self.itemSpacing
    }

    private func drawNetworkGroup(_ symbolName: String, color: NSColor, text: String, x: CGFloat, midY: CGFloat, ctx: CGContext, dark: Bool) {
        if let icon = Self.icon(symbolName, size: 8, weight: .bold, color: color, dark: dark) {
            drawSymbol(icon, slotWidth: Self.arrowWidth, midY: midY, x: x, ctx: ctx)
        }
        drawText(text, x: x + Self.arrowWidth + Self.arrowGap, width: Self.networkWidth, midY: midY, ctx: ctx)
    }

    private func barColor(metric: Metric, fraction: Double, warning: Double, critical: Double) -> NSColor {
        if fraction >= critical { return Theme.criticalNS }
        if fraction >= warning { return Theme.warningNS }
        switch metric {
        case .cpu: return Theme.cpuNS
        case .memory: return Theme.memoryNS
        case .disk: return Theme.diskNS
        case .network: return Theme.downloadNS
        }
    }

    private func drawSymbol(_ symbol: CGImage, slotWidth: CGFloat, midY: CGFloat, x: CGFloat, ctx: CGContext) {
        // 图标以 2x 栅格化缓存
        let fullW = CGFloat(symbol.width) / 2
        let fullH = CGFloat(symbol.height) / 2
        let w = min(fullW, slotWidth)
        let h = min(fullH, 12)
        ctx.draw(symbol, in: CGRect(x: x + (slotWidth - w) / 2, y: midY - h / 2, width: w, height: h))
    }

    private func drawText(_ text: String, x: CGFloat, width: CGFloat, midY: CGFloat, ctx: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.textFont,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): NSColor.labelColor.cgColor,
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        var ascent: CGFloat = 0
        var descent: CGFloat = 0
        var leading: CGFloat = 0
        CTLineGetTypographicBounds(line, &ascent, &descent, &leading)
        ctx.saveGState()
        ctx.clip(to: CGRect(x: x, y: midY - 8, width: width, height: 16))
        ctx.textPosition = CGPoint(x: x, y: midY - (ascent + descent) / 2 + descent)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }

    // MARK: - 缓存资源

    private static let textFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    private static var iconCache: [String: CGImage] = [:]

    /// SF Symbol 预栅格化为 2x CGImage（浅色 / 深色各一份）。
    private static func icon(_ name: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, dark: Bool) -> CGImage? {
        let key = "\(name)|\(size)|\(weight.rawValue)|\(dark)"
        if let cached = iconCache[key] { return cached }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: weight)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: color))
        guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config) else {
            return nil
        }
        let scale: CGFloat = 2
        let logical = NSSize(width: ceil(image.size.width), height: ceil(image.size.height))
        guard logical.width > 0, logical.height > 0,
              let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                         pixelsWide: Int(logical.width * scale), pixelsHigh: Int(logical.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = logical
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        appearance.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            image.draw(in: NSRect(origin: .zero, size: logical), from: .zero, operation: .sourceOver, fraction: 1)
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let cg = rep.cgImage else { return nil }
        iconCache[key] = cg
        return cg
    }
}
