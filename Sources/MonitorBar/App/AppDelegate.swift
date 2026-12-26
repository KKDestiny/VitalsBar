import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: Settings!
    private var center: MetricsCenter!
    private var ui: PopoverState!
    private var controller: StatusBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings = Settings()
        ui = PopoverState()
        center = MetricsCenter(settings: settings)
        controller = StatusBarController(settings: settings, center: center, ui: ui)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: nil) { [weak center] _ in
            center?.resetBaselines()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        center?.shutdown()
        controller?.remove()
    }
}
