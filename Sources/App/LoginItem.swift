// Whether macOS opens the app when the person logs in. macOS keeps that, so it is asked each time.

import ServiceManagement

enum LoginItem {
    case off, on
    /// Asked for, but turned off under System Settings › General › Login Items.
    case refused

    /// Only an app of its own can be opened at login; nil for a bare program.
    static var now: LoginItem? {
        guard Bundle.main.bundleIdentifier != nil else { return nil }
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .refused
        default: return .off
        }
    }

    static func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            print("open at login: \(error.localizedDescription)")
        }
    }

    static func openSettings() { SMAppService.openSystemSettingsLoginItems() }
}
