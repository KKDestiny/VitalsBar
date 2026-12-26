import AppKit
import SwiftUI
import Combine

/// 管理 NSStatusItem 与下拉面板（NSPopover）。
final class StatusBarController: NSObject, NSPopoverDelegate {
    private let settings: Settings
    private let center: MetricsCenter
    private let ui: PopoverState
    private let statusItem: NSStatusItem
    private let barView = MenuBarView()
    private let popover = NSPopover()
    private var aboutWindow: NSWindow?
    private var lastCloseStart = Date.distantPast
    private var cancellables = Set<AnyCancellable>()

    init(settings: Settings, center: MetricsCenter, ui: PopoverState) {
        self.settings = settings
        self.center = center
        self.ui = ui
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        barView.onClick = { [weak self] in self?.togglePopover() }
        barView.onRightClick = { [weak self] point, view in self?.showContextMenu(at: point, in: view) }
        statusItem.view = barView
        popover.delegate = self
        popover.behavior = .transient
        popover.animates = true
        settings.objectWillChange
            .sink { [weak self] _ in DispatchQueue.main.async { self?.relayout() } }
            .store(in: &cancellables)
        center.$current
            .sink { [weak self] _ in self?.refreshBar() }
            .store(in: &cancellables)
        ui.$isPopoverShown
            .sink { [weak self] _ in self?.refreshBar() }
            .store(in: &cancellables)
        relayout()
    }

    func remove() {
        popover.close()
        NSStatusBar.system.removeStatusItem(statusItem)
    }

    private func relayout() {
        let width = MenuBarView.width(for: settings)
        statusItem.length = width
        barView.frame = NSRect(x: 0, y: 0, width: width, height: ui.barHeight)
        refreshBar()
    }

    private func refreshBar() {
        barView.update(sample: center.current, settings: settings, highlighted: ui.isPopoverShown)
    }

    // MARK: - 面板开关

    private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
            return
        }
        // 点击面板外部时 transient 行为会先关闭面板，同一次点击紧接着触发这里；忽略以免又打开
        if Date().timeIntervalSince(lastCloseStart) < 0.4 { return }
        showPopover()
    }

    private func showPopover() {
        let root = PopoverRootView(settings: settings, center: center, ui: ui)
        popover.contentViewController = NSHostingController(rootView: root)
        popover.contentSize = PopoverRootView.size
        NSApp.activate(ignoringOtherApps: true)
        ui.isPopoverShown = true
        center.setPopoverVisible(true)
        popover.show(relativeTo: barView.bounds, of: barView, preferredEdge: .minY)
    }

    func popoverWillClose(_ notification: Notification) {
        lastCloseStart = Date()
    }

    func popoverDidClose(_ notification: Notification) {
        ui.isPopoverShown = false
        center.setPopoverVisible(false)
    }

    // MARK: - 右键菜单

    private func showContextMenu(at point: NSPoint, in view: NSView) {
        let menu = NSMenu()
        let open = menu.addItem(withTitle: "打开面板", action: #selector(openPopoverAction), keyEquivalent: "")
        open.target = self
        menu.addItem(.separator())
        let login = menu.addItem(withTitle: "开机自动启动", action: #selector(toggleLaunchAtLoginAction), keyEquivalent: "")
        login.target = self
        login.state = settings.launchAtLogin ? .on : .off
        menu.addItem(.separator())
        let about = menu.addItem(withTitle: "关于 MonitorBar", action: #selector(openAboutAction), keyEquivalent: "")
        about.target = self
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "退出 MonitorBar", action: #selector(quitAction), keyEquivalent: "q")
        quit.target = self
        menu.popUp(positioning: nil, at: point, in: view)
    }

    @objc private func openAboutAction() {
        showAboutWindow()
    }

    /// 打开（或前置）「关于」窗口。
    private func showAboutWindow() {
        if aboutWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(origin: .zero, size: AboutView.size),
                styleMask: [.titled, .closable],
                backing: .buffered,
                defer: false
            )
            window.title = "关于 MonitorBar"
            window.contentViewController = NSHostingController(rootView: AboutView(version: settings.version))
            window.isReleasedWhenClosed = false
            window.center()
            aboutWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        aboutWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func openPopoverAction() {
        if !popover.isShown { showPopover() }
    }

    @objc private func toggleLaunchAtLoginAction() {
        settings.launchAtLogin.toggle()
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
