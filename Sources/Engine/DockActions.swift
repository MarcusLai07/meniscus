// What the dock does to other apps (docs/DOCK.md, "Tiles" and "The right-click menu"): open them, bring them forward, hide
// and quit them, show them in Finder, press their menus' entries, and open the Trash.
// An app is its bundle identifier, or its path where it has none, as `RunningApp` has it. Nothing is done for minimised
// windows, which the dock leaves to macOS (research/023 A).

import AppKit
import BarModel

public enum DockActions {
    /// Opens it, or brings it forward when it runs. As from Finder, an app with no window opens one.
    public static func open(_ app: String) {
        guard let url = DockWatch.url(app) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }

    /// Every running copy.
    public static func hide(_ app: String) {
        for copy in running(app) { copy.hide() }
    }

    /// Shows the Trash in Finder.
    public static func openTrash() {
        guard let trash = FileManager.default.urls(for: .trashDirectory, in: .userDomainMask).first else { return }
        NSWorkspace.shared.open(trash)
    }

    /// Every running copy, or force quits them.
    public static func quit(_ app: String, force: Bool) {
        for copy in running(app) { _ = force ? copy.forceTerminate() : copy.terminate() }
    }

    public static func showInFinder(_ app: String) {
        guard let url = DockWatch.url(app) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// The app brought forward, then an entry of its menus pressed. Forward without the reopen that `open` sends, which
    /// opens a window of its own in an app that has none: through Accessibility, as a click on its window would, or asked of
    /// macOS if that fails. Off the main thread with a 0.3 s timeout, as `Actuator.press` does: an app that doesn't answer
    /// can't hold us up.
    public static func press(_ entry: AXUIElement, bringingForward app: String) {
        guard let copy = running(app).first else { return }
        let element = AXUIElementCreateApplication(copy.processIdentifier)
        DispatchQueue.global(qos: .userInitiated).async {
            AXUIElementSetMessagingTimeout(element, 0.3)
            if AXUIElementSetAttributeValue(element, kAXFrontmostAttribute as CFString, kCFBooleanTrue) != .success {
                _ = copy.activate(options: [])
            }
            AXUIElementSetMessagingTimeout(entry, 0.3)
            _ = AXUIElementPerformAction(entry, kAXPressAction as CFString)
        }
    }

    /// Files dropped on an app's tile.
    public static func open(_ files: [URL], with app: String) {
        guard let url = DockWatch.url(app) else { return }
        NSWorkspace.shared.open(files, withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Files dropped on the Trash.
    public static func trash(_ files: [URL]) {
        NSWorkspace.shared.recycle(files)
    }

    /// The first running copy's process, whose menus can be read.
    public static func process(_ app: String) -> pid_t? {
        running(app).first?.processIdentifier
    }

    static func running(_ app: String) -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { ($0.bundleIdentifier ?? $0.bundleURL?.path) == app }
    }
}
