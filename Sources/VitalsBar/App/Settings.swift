import Foundation
import Combine
import ServiceManagement

/// 用户设置，变更即持久化到 UserDefaults。
final class Settings: ObservableObject {
    static let intervalOptions: [Double] = [1, 2, 3, 5]

    @Published var showCPU: Bool { didSet { persist() } }
    @Published var showMemory: Bool { didSet { persist() } }
    @Published var showDisk: Bool { didSet { persist() } }
    @Published var showNetwork: Bool { didSet { persist() } }
    @Published var showPercent: Bool { didSet { persist() } }
    @Published var refreshInterval: Double { didSet { persist() } }
    @Published var axisClock: Bool { didSet { persist() } }
    @Published var launchAtLogin: Bool { didSet { if !syncing { setLaunchAtLogin(launchAtLogin) } } }
    @Published var launchAtLoginError: String?

    private let defaults: UserDefaults
    private var loading = true
    private var syncing = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        showCPU = defaults.object(forKey: "mb.showCPU") as? Bool ?? true
        showMemory = defaults.object(forKey: "mb.showMemory") as? Bool ?? true
        showDisk = defaults.object(forKey: "mb.showDisk") as? Bool ?? true
        showNetwork = defaults.object(forKey: "mb.showNetwork") as? Bool ?? true
        showPercent = defaults.object(forKey: "mb.showPercent") as? Bool ?? true
        let interval = defaults.double(forKey: "mb.refreshInterval")
        refreshInterval = Self.intervalOptions.contains(interval) ? interval : 1
        axisClock = defaults.object(forKey: "mb.axisClock") as? Bool ?? true
        launchAtLogin = Self.isLaunchAtLoginEnabled()
        loading = false
    }

    private func persist() {
        guard !loading else { return }
        defaults.set(showCPU, forKey: "mb.showCPU")
        defaults.set(showMemory, forKey: "mb.showMemory")
        defaults.set(showDisk, forKey: "mb.showDisk")
        defaults.set(showNetwork, forKey: "mb.showNetwork")
        defaults.set(showPercent, forKey: "mb.showPercent")
        defaults.set(refreshInterval, forKey: "mb.refreshInterval")
        defaults.set(axisClock, forKey: "mb.axisClock")
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        guard !loading else { return }
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLoginError = error.localizedDescription
            let actual = Self.isLaunchAtLoginEnabled()
            DispatchQueue.main.async { [weak self] in
                guard let self, self.launchAtLogin != actual else { return }
                self.syncing = true
                self.launchAtLogin = actual
                self.syncing = false
            }
        }
    }

    private static func isLaunchAtLoginEnabled() -> Bool {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return false }
        return SMAppService.mainApp.status == .enabled
    }

    var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return short ?? "dev"
    }
}
