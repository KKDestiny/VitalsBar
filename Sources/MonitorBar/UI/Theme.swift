import SwiftUI
import AppKit

enum Theme {
    // 动态 NSColor（SwiftUI 与 AppKit 自绘都能用，随浅色/深色外观自动切换）
    static let cpuNS = adaptiveNS(light: 0x007AFF, dark: 0x0A84FF)
    static let memoryNS = adaptiveNS(light: 0xAF52DE, dark: 0xBF5AF2)
    static let diskNS = adaptiveNS(light: 0x2AA6B8, dark: 0x64D2FF)
    static let diskWriteNS = adaptiveNS(light: 0xFF9500, dark: 0xFF9F0A)
    static let downloadNS = adaptiveNS(light: 0x28B446, dark: 0x30D158)
    static let uploadNS = adaptiveNS(light: 0x5856D6, dark: 0x5E5CE6)
    static let warningNS = adaptiveNS(light: 0xFF9500, dark: 0xFF9F0A)
    static let criticalNS = adaptiveNS(light: 0xE5322A, dark: 0xFF453A)

    static let cpu = Color(nsColor: cpuNS)
    static let memory = Color(nsColor: memoryNS)
    static let disk = Color(nsColor: diskNS)
    static let diskWrite = Color(nsColor: diskWriteNS)
    static let download = Color(nsColor: downloadNS)
    static let upload = Color(nsColor: uploadNS)
    static let warning = Color(nsColor: warningNS)
    static let critical = Color(nsColor: criticalNS)

    /// 超过阈值时切换为警示色。
    static func levelColor(base: Color, fraction: Double, warning: Double, critical: Double) -> Color {
        if fraction >= critical { return Theme.critical }
        if fraction >= warning { return Theme.warning }
        return base
    }

    static func adaptiveNS(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil, dynamicProvider: { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(hex: dark)
                : NSColor(hex: light)
        })
    }

    static func font(_ size: CGFloat, weight: Font.Weight = .regular, mono: Bool = false) -> Font {
        let base = Font.system(size: size, weight: weight)
        return mono ? base.monospacedDigit() : base
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
