// What the Mail and Notes widgets share: what their cards show while the app can't be asked, and the way to the app.

import AppKit
import BarModel
import Engine
import SwiftUI

@MainActor
enum OtherApp {
    /// Only for a click: it opens the app.
    static func open(_ bundle: String) {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
    }

    static func openAutomationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(url) }
    }

    /// Calls `changed` as that app opens or quits, until `forget`.
    static func watch(_ bundle: String, _ changed: @escaping @MainActor () -> Void) -> [NSObjectProtocol] {
        [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification].map { name in
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { note in
                guard (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == bundle else { return }
                MainActor.assumeIsolated { changed() }
            }
        }
    }

    static func forget(_ observers: [NSObjectProtocol]) {
        observers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    /// The first lines of `--check`, and whether a script may run.
    static func check(_ bundle: String) async -> (lines: [String], allowed: Bool) {
        let (open, access) = await Task.detached { (AppScripts.isOpen(bundle), AppScripts.access(bundle)) }.value
        let permission = switch access {
        case .closed: "can’t be told while it is closed"
        case .ask: "not asked yet"
        case .denied: "not allowed"
        case .allowed: "allowed"
        }
        return (["app open: \(open ? "yes" : "no")", "permission: \(permission)"], access == .allowed)
    }

    static func run(_ script: String, in bundle: String, _ arguments: [String] = []) async -> Result<String, ScriptFault> {
        await withCheckedContinuation { done in
            AppScripts.run(script, in: bundle, arguments) { done.resume(returning: $0) }
        }
    }
}

/// Why nothing can be shown: the app is closed, or macOS hasn't said yes. Nothing for `allowed`.
struct AppGate: View {
    var access: AppAccess
    var name: String
    var symbol: String
    /// What it reads, after "Meniscus".
    var reads: String
    var theme: Theme
    var open: () -> Void
    var ask: () -> Void

    var body: some View {
        switch access {
        case .closed:
            CardPool(theme: theme, spacing: 4) {
                Text("\(name) is closed").font(theme.font(15, .bold))
                Text("Meniscus only asks \(name) while it is open, so it never opens it by itself. This comes back when \(name) does.")
                    .font(theme.font(12.5, .medium)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
            }
            CardButton(title: "Open \(name)", strong: true, wide: true, theme: theme, action: open)
        case .ask:
            CardAsk(symbol: symbol, title: "Let Meniscus read \(name)", text: "It \(reads), only while \(name) is open. Nothing leaves this Mac. macOS asks once.",
                    button: "Allow…", theme: theme, action: ask)
        case .denied:
            CardAsk(symbol: "lock", title: "\(name) isn’t allowed", text: "Turn on \(name) under Meniscus in System Settings › Privacy & Security › Automation.",
                    button: "Open System Settings", theme: theme) { OtherApp.openAutomationSettings() }
        case .allowed: EmptyView()
        }
    }
}
