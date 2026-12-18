// What VoiceOver finds in a view, for the checks in `--panels` (docs/THEMES.md): a kit draws its own controls, and they have to say
// what macOS's say. SwiftUI tells only who asks from outside, as VoiceOver does, so the view is in a window that nobody sees: clear,
// off every display, and in an app that is never in front.

import AppKit
import ApplicationServices
import SwiftUI

enum Spoken {
    /// Why nothing can be asked now: without the permission, or behind the lock, macOS names no windows.
    static var hindrance: String? {
        if !AXIsProcessTrusted() { return "without the Accessibility permission" }
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool == true ? "while the screen is locked" : nil
    }

    /// Its texts and controls, each as "role name = value", in alphabetical order. A control's label beside it counts as its name.
    @MainActor static func lines<Content: View>(_ content: Content, _ size: CGSize) -> [String] {
        let view = NSHostingView(rootView: content)
        view.sizingOptions = []
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size), styleMask: .borderless, backing: .buffered, defer: false)
        (window.contentView, window.alphaValue, window.ignoresMouseEvents) = (view, 0, true)
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        func turn(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
        turn(0.1)
        // The first time only tells SwiftUI that somebody asks. It has everything once two answers are alike.
        var found = read(), last = -1
        for _ in 0 ..< 12 where found.count < 6 || found.count != last {
            turn(0.1)
            (last, found) = (found.count, read())
        }
        var lines: [String] = [], choice: String?
        for (index, (role, name, value)) in found.enumerated() {
            let before = index > 0 ? found[index - 1] : ("", "", ""), next = index + 1 < found.count ? found[index + 1] : ("", "", "")
            let isText = role == kAXStaticTextRole, follows = next.0 != kAXStaticTextRole && !next.0.isEmpty
            if isText, follows, ["", value].contains(next.1), ![kAXHeadingRole, kAXButtonRole, kAXBusyIndicatorRole].contains(next.0) { continue }
            let title = name.isEmpty && before.0 == kAXStaticTextRole && !isText && role != kAXBusyIndicatorRole ? before.2 : name
            // One of a few is the same choice in a menu and side by side.
            switch role {
            case kAXRadioGroupRole: choice = title
            case kAXRadioButtonRole where choice != nil: if value == "1" { lines.append("choice \(choice ?? "") = \(name)") }
            case kAXPopUpButtonRole: lines.append("choice \(title) = \(value)")
            default: lines.append("\(role) \(title) = \(value)")
            }
        }
        return lines.sorted()
    }

    private static let kAXHeadingRole = "AXHeading"
    /// What only holds others, or is macOS's own around them.
    private static let silent: Set = ["AXWindow", "AXGroup", "AXScrollArea", "AXOpaqueProviderGroup", "AXValueIndicator", "AXOutline", "AXRow", "AXCell", "AXColumn", "AXTable", "AXImage"]

    /// On the main thread: macOS answers a question about its own process on the thread that asks.
    @MainActor private static func read() -> [(String, String, String)] {
        var found: [(String, String, String)] = []
        func get(_ element: AXUIElement, _ name: String) -> AnyObject? {
            var value: AnyObject?
            return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
        }
        func walk(_ element: AXUIElement, _ depth: Int) {
            let role = get(element, kAXRoleAttribute) as? String ?? "", name = [kAXDescriptionAttribute, kAXTitleAttribute].lazy.compactMap { get(element, $0) as? String }.first { !$0.isEmpty } ?? ""
            // One that has just gone answers as the app itself, which would lead round for ever.
            guard role != kAXScrollBarRole, role != kAXApplicationRole, depth < 40 else { return }
            let value = get(element, kAXValueAttribute)
            if !silent.contains(role) || !name.isEmpty { found.append((role, name, (value as? String) ?? (value as? NSNumber)?.stringValue ?? "")) }
            for child in get(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, depth + 1) }
        }
        for window in get(AXUIElementCreateApplication(getpid()), kAXWindowsAttribute) as? [AXUIElement] ?? [] { walk(window, 0) }
        return found
    }
}
