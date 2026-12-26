// 生成应用图标：深色渐变圆角方块 + 三条彩色指标条 + 上下行箭头
// 用法: swift Scripts/make-icon.swift  → 输出 Resources/AppIcon.iconset/
import AppKit

let outputDir = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "Resources/AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: outputDir, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func drawIcon(_ ctx: CGContext, size: CGFloat) {
    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let inset = size * 0.09
    let body = rect.insetBy(dx: inset, dy: inset)
    let radius = size * 0.2
    let path = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

    // 背景
    ctx.saveGState()
    path.addClip()
    let gradient = NSGradient(colors: [color(0x27356B), color(0x0E1533)])!
    gradient.draw(in: path, angle: -90)

    // 顶部高光
    let glow = NSGradient(colors: [color(0xFFFFFF, 0.18), color(0xFFFFFF, 0.0)])!
    glow.draw(in: NSBezierPath(rect: CGRect(x: body.minX, y: body.midY, width: body.width, height: body.height / 2)), angle: 90)

    // 指标条
    let trackAlpha: CGFloat = 0.22
    let barX = body.minX + body.width * 0.17
    let barWidth = body.width * 0.66
    let barHeight = size * 0.068
    let rows: [(y: CGFloat, fraction: CGFloat, color: NSColor)] = [
        (body.maxY - body.height * 0.27, 0.72, color(0x3B82F6)),
        (body.maxY - body.height * 0.47, 0.50, color(0xC084FC)),
        (body.maxY - body.height * 0.67, 0.30, color(0x4ADE80)),
    ]
    for row in rows {
        let track = NSRect(x: barX, y: row.y, width: barWidth, height: barHeight)
        color(0xFFFFFF, trackAlpha).setFill()
        NSBezierPath(roundedRect: track, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
        let fill = NSRect(x: barX, y: row.y, width: barWidth * row.fraction, height: barHeight)
        row.color.setFill()
        NSBezierPath(roundedRect: fill, xRadius: barHeight / 2, yRadius: barHeight / 2).fill()
    }

    // 右下角上下行箭头
    let arrow = color(0xF8FAFC)
    arrow.setStroke()
    let scale = size / 1024
    let lineWidth = 34 * scale
    let cx = body.maxX - body.width * 0.16
    let cy = body.minY + body.height * 0.20
    for direction in [1.0, -1.0] {
        let p = NSBezierPath()
        p.lineWidth = lineWidth
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        let x = cx + (direction > 0 ? 70 : -70) * scale
        let half = 46 * scale
        let shaft = 150 * scale
        p.move(to: NSPoint(x: x, y: cy - direction * shaft / 2))
        p.line(to: NSPoint(x: x, y: cy + direction * shaft / 2))
        p.move(to: NSPoint(x: x - half, y: cy + direction * (shaft / 2 - half)))
        p.line(to: NSPoint(x: x, y: cy + direction * shaft / 2))
        p.line(to: NSPoint(x: x + half, y: cy + direction * (shaft / 2 - half)))
        p.stroke()
    }
    ctx.restoreGState()
}

func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    drawIcon(ctx.cgContext, size: CGFloat(pixels))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let entries: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for entry in entries {
    let url = URL(fileURLWithPath: outputDir).appendingPathComponent("\(entry.name).png")
    try! render(pixels: entry.pixels).write(to: url)
}
print("iconset written to \(outputDir)")
