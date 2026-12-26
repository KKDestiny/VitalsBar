#if DEBUG
import AppKit
import SwiftUI

/// 开发自用：`MonitorBar --preview <dir>` 采样数秒后把各视图离屏渲染成 PNG，便于不截屏检查 UI。
enum PreviewRunner {
    static func run(to directory: String) {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        // 预览二进制不在 .app 包里，手动加载图标，保证「关于」页截图真实
        if let icon = NSImage(contentsOfFile: "Resources/AppIcon.icns") {
            application.applicationIconImage = icon
        }
        let suiteName = "monitorbar.preview"
        UserDefaults.standard.removePersistentDomain(forName: suiteName)
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let settings = Settings(defaults: defaults)
        let ui = PopoverState()
        let center = MetricsCenter(settings: settings)
        center.setPopoverVisible(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
            Task { @MainActor in
                render(center: center, settings: settings, ui: ui, to: directory)
                center.shutdown()
                exit(0)
            }
        }
        application.run()
    }

    @MainActor
    private static func render(center: MetricsCenter, settings: Settings, ui: PopoverState, to directory: String) {
        try? FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        func save<V: View>(_ view: V, size: CGSize, dark: Bool, _ name: String) {
            guard let png = snapshot(view, size: size, dark: dark)?.representation(using: .png, properties: [:]) else {
                print("render failed: \(name)")
                return
            }
            let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
            do {
                try png.write(to: url)
                print("wrote \(url.path)")
            } catch {
                print("write failed: \(error)")
            }
        }

        let root = PopoverRootView(settings: settings, center: center, ui: ui)
        for tab in PopoverState.Tab.allCases {
            ui.tab = tab
            save(root, size: PopoverRootView.size, dark: true, "popover-\(tab.rawValue)-dark")
        }
        ui.tab = .overview
        save(root, size: PopoverRootView.size, dark: false, "popover-overview-light")
        for sort in ProcessSort.allCases {
            ui.processSort = sort
            ui.tab = .processes
            save(root, size: PopoverRootView.size, dark: true, "popover-processes-\(sort.rawValue)-dark")
        }
        ui.tab = .overview
        for metric in Metric.allCases {
            ui.chartMetric = metric
            save(root, size: PopoverRootView.size, dark: true, "popover-chart-\(metric.rawValue)-dark")
        }
        let previewVersion: String = {
            if settings.version != "dev" { return settings.version }
            guard let data = FileManager.default.contents(atPath: "Resources/Info.plist"),
                  let dict = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
                  let value = dict["CFBundleShortVersionString"] as? String else { return settings.version }
            return value
        }()
        let about = AboutView(version: previewVersion)
        save(about, size: AboutView.size, dark: true, "about-dark")
        save(about, size: AboutView.size, dark: false, "about-light")

        func saveBar(width: CGFloat, dark: Bool, _ name: String) {
            guard let png = menuBarSnapshot(center: center, settings: settings, width: width, dark: dark)?
                .representation(using: .png, properties: [:]) else {
                print("render failed: \(name)")
                return
            }
            let url = URL(fileURLWithPath: directory).appendingPathComponent("\(name).png")
            try? png.write(to: url)
            print("wrote \(url.path)")
        }
        let barWidth = MenuBarView.width(for: settings)
        saveBar(width: barWidth, dark: true, "statusbar-dark")
        saveBar(width: barWidth, dark: false, "statusbar-light")
        settings.showPercent = false
        saveBar(width: MenuBarView.width(for: settings), dark: true, "statusbar-compact-dark")
    }

    /// 渲染 AppKit 自绘的菜单栏视图。
    @MainActor
    private static func menuBarSnapshot(center: MetricsCenter, settings: Settings, width: CGFloat, dark: Bool) -> NSBitmapImageRep? {
        let height: CGFloat = 24
        let view = MenuBarView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        view.update(sample: center.current, settings: settings, highlighted: false)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: height), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isOpaque = true
        window.backgroundColor = NSColor(white: dark ? 0.11 : 0.95, alpha: 1)
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        window.displayIfNeeded()
        let target = view.superview ?? view
        guard let rep = target.bitmapImageRepForCachingDisplay(in: target.bounds) else {
            window.orderOut(nil)
            window.close()
            return nil
        }
        target.cacheDisplay(in: target.bounds, to: rep)
        window.orderOut(nil)
        window.close()
        return rep
    }

    /// 用屏幕外的不透明窗口真实渲染（ImageRenderer 不支持 AppKit 控件与 ScrollView，且会丢失半透明）。
    @MainActor
    private static func snapshot<V: View>(_ view: V, size: CGSize, dark: Bool) -> NSBitmapImageRep? {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.isOpaque = true
        window.backgroundColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(white: 0.11, alpha: 1)
                : NSColor(white: 0.95, alpha: 1)
        }
        window.hasShadow = false
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()
        window.setFrameOrigin(NSPoint(x: -30000, y: -30000))
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        window.displayIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let target = host.superview ?? host
        guard let rep = target.bitmapImageRepForCachingDisplay(in: target.bounds) else {
            window.orderOut(nil)
            window.close()
            return nil
        }
        target.cacheDisplay(in: target.bounds, to: rep)
        window.orderOut(nil)
        window.close()
        return rep
    }
}
#endif
