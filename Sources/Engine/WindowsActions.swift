// What the Windows widget does to a window (docs/widgets/windows.md), by Accessibility, and what it asks the window list while one
// is dragged. Everything that asks an app is for a thread off the main one.

import AppKit
import BarModel
import MeniscusAX

public enum WindowsActions {
    private static let patience: Float = 0.3

    /// The window the app has the keyboard in, or its main one, or its first.
    public static func front(of process: pid_t) -> AppWindowRef? {
        let app = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(app, patience)
        let window = axElement(app, kAXFocusedWindowAttribute as String) ?? axElement(app, kAXMainWindowAttribute as String)
            ?? axChildren(app, kAXWindowsAttribute as String).first
        return window.map { AppWindowRef($0) }
    }

    /// Whether its place and its size may be set. Nothing is set.
    public static func settable(_ window: AppWindowRef) -> (position: Bool, size: Bool) {
        AXUIElementSetMessagingTimeout(window.element, patience)
        func may(_ attribute: String) -> Bool {
            var answer: DarwinBoolean = false
            return AXUIElementIsAttributeSettable(window.element, attribute as CFString, &answer) == .success && answer.boolValue
        }
        return (may(kAXPositionAttribute as String), may(kAXSizeAttribute as String))
    }

    public enum Moved: Sendable, Equatable {
        case done(CGRect)
        /// It wouldn't take the size; it is where it could be.
        case otherSize(CGRect)
        /// Full screen, minimised, or one that stays where it is.
        case fixed
        case silent, closed
    }

    /// Puts it at `target`, and keeps it on the screen when it won't be that size.
    public static func move(_ window: AppWindowRef, to target: CGRect, within area: CGRect, gap: CGFloat) -> Moved {
        switch AppWindows.place(window) {
        case .fixed: return .fixed
        case .silent: return .silent
        case .closed: return .closed
        case .at: break
        }
        guard settable(window).position else { return .fixed }
        guard let got = AppWindows.put(window, at: target) else { return .silent }
        func differs(_ one: CGRect) -> Bool { abs(one.width - target.width) > 2 || abs(one.height - target.height) > 2 }
        guard differs(got) else { return .done(got) }
        let point = WindowRoom.kept(got.size, asked: target, in: area, gap: gap)
        let again = AppWindows.put(window, at: CGRect(origin: point, size: got.size)) ?? got
        return .otherSize(again)
    }

    /// Out of the Dock or a hidden app, and to the front.
    public static func bring(_ window: AppWindowRef, of process: pid_t, minimised: Bool) {
        if let app = NSRunningApplication(processIdentifier: process), app.isHidden { app.unhide() }
        AXUIElementSetMessagingTimeout(window.element, patience)
        if minimised { AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
        AppWindows.raise(window, of: process)
    }

    /// Presses its close button. An app with something unsaved asks about it, as for a click.
    public static func close(_ window: AppWindowRef) {
        AXUIElementSetMessagingTimeout(window.element, patience)
        guard let button = axElement(window.element, kAXCloseButtonAttribute as String) else { return }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
    }

    public static func hide(_ process: pid_t) { NSRunningApplication(processIdentifier: process)?.hide() }

    /// The ordinary window under a point, from the window list alone, so that no app is asked at every press.
    public static func under(_ point: CGPoint) -> (number: Int, process: pid_t, frame: CGRect)? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for entry in list {
            guard entry[kCGWindowLayer as String] as? Int == 0, entry[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let frame = bounds(entry), frame.contains(point) else { continue }
            guard let number = entry[kCGWindowNumber as String] as? Int, let process = entry[kCGWindowOwnerPID as String] as? pid_t, process != getpid() else { return nil }
            return (number, process, frame)
        }
        return nil
    }

    /// Where a window is now, by its number.
    public static func frame(of number: Int) -> CGRect? {
        (CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(number)) as? [[String: Any]])?.first.flatMap(bounds)
    }

    private static func bounds(_ entry: [String: Any]) -> CGRect? {
        (entry[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }
    }

    /// The same window through Accessibility.
    public static func find(number: Int, of process: pid_t, at frame: CGRect) -> AppWindowRef? {
        AppWindows.find(AppWindow(id: number, title: nil, frame: frame, onScreen: true), of: process)
    }

    /// System Settings › Desktop & Dock › "Drag windows to screen edges": on until it was turned off.
    public static var systemTilesByDragging: Bool { systemFlag("EnableTilingByEdgeDrag", unset: true) }
    public static var stageManager: Bool { systemFlag("GloballyEnabled", unset: false) }

    private static func systemFlag(_ key: String, unset: Bool) -> Bool {
        let domain = "com.apple.WindowManager" as CFString
        CFPreferencesAppSynchronize(domain)
        return CFPreferencesCopyAppValue(key as CFString, domain) as? Bool ?? unset
    }
}
