import AppKit

#if DEBUG
if let index = CommandLine.arguments.firstIndex(of: "--preview"), index + 1 < CommandLine.arguments.count {
    PreviewRunner.run(to: CommandLine.arguments[index + 1])
    exit(0)
}
#endif

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
