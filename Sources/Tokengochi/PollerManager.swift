import ServiceManagement
import SwiftUI

@MainActor
final class PollerManager: ObservableObject {
    @Published private(set) var isEnabled: Bool
    @Published private(set) var lastError: String?

    private static let plistName = "com.tokengochi.poller.plist"
    private static let optOutKey = "pollerOptOut"

    private let service = SMAppService.agent(plistName: PollerManager.plistName)

    init() {
        isEnabled = service.status == .enabled
    }

    func refresh() {
        let enabled = service.status == .enabled
        if isEnabled != enabled { isEnabled = enabled }
    }

    static func enableIfNeededOnLaunch() {
        guard !UserDefaults.standard.bool(forKey: optOutKey) else { return }
        let service = SMAppService.agent(plistName: plistName)
        guard service.status != .enabled else { return }
        try? service.register()
    }

    func enableIfNeeded() {
        refresh()
        guard !isEnabled, !UserDefaults.standard.bool(forKey: Self.optOutKey) else { return }
        setEnabled(true)
    }

    func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                try service.register()
                UserDefaults.standard.set(false, forKey: Self.optOutKey)
            } else {
                try service.unregister()
                UserDefaults.standard.set(true, forKey: Self.optOutKey)
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }
}
