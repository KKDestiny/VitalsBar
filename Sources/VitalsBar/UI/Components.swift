import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ProgressBar: View {
    var value: Double
    var color: Color
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                Capsule()
                    .fill(color)
                    .frame(width: max(height, geo.size.width * CGFloat(min(max(value, 0), 1))))
            }
            .clipShape(Capsule())
        }
        .frame(height: height)
    }
}

/// 应用图标缓存。NSWorkspace 需在主线程调用，这里只从视图 body 访问。
final class IconLoader {
    static let shared = IconLoader()
    private let cache = NSCache<NSString, NSImage>()
    private let fallback = NSWorkspace.shared.icon(for: UTType.application)

    func icon(forPath path: String?) -> NSImage {
        guard let path else { return fallback }
        if let cached = cache.object(forKey: path as NSString) { return cached }
        let icon = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(icon, forKey: path as NSString)
        return icon
    }
}

struct AppIcon: View {
    let path: String?
    var size: CGFloat = 20

    /// .app 包用其真实图标；裸可执行文件（系统守护进程等）用统一的齿轮图标，避免刺眼的白色占位图。
    private var isBundle: Bool { path.map { $0.hasSuffix(".app") } ?? false }

    var body: some View {
        if isBundle, let path {
            Image(nsImage: IconLoader.shared.icon(forPath: path))
                .resizable()
                .frame(width: size, height: size)
        } else {
            Image(systemName: "gearshape.fill")
                .font(.system(size: size * 0.6))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}

/// 菜单栏上的"关闭"等小图标按钮。
struct IconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 22, height: 22)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct KeyLine: View {
    let label: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .font(Theme.font(9))
                .foregroundStyle(.tertiary)
                .frame(width: 34, alignment: .leading)
            Text(value)
                .font(Theme.font(11, mono: true))
                .textSelection(.enabled)
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}
