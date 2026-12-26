import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var settings: Settings!
    private var center: MetricsCenter!
    private var ui: PopoverState!
    private var controller: StatusBarController!
    private var wakeObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings = Settings()
        ui = PopoverState()
        center = MetricsCenter(settings: settings)
        controller = StatusBarController(settings: settings, center: center, ui: ui)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: nil
        ) { [weak center] _ in
            center?.resetBaselines()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
        }
        center?.shutdown()
        controller?.remove()
    }
}
