// The windows the Windows widget works with (docs/widgets/windows.md): every app's, as Accessibility has them, each with its
// entry in the window list for its place from the front and its picture. Kept in memory only, and only while it is used.

import AppKit
import BarModel
import MeniscusAX

public struct OpenWindow: @unchecked Sendable {
    /// The window list's number, or a number below zero where it can't be told.
    public let key: Int
    public let number: Int?
    public let process: pid_t
    /// The app's bundle identifier, and its name.
    public let bundle, app: String
    public let title: String
    public let frame: CGRect
    public let isMinimised, isHidden: Bool
    public let ref: AppWindowRef
    /// Its place from the front among what is on screen; nil when it isn't.
    public let depth: Int?
    /// Where the window list has it is where Accessibility does: not minimised, away, or shrunk to Stage Manager's strip.
    public let isInPlace: Bool
}

/// An app with a place in the Dock, as it was when asked.
public struct OpenApp: Sendable {
    public let process: pid_t
    public let bundle, name: String
    public let isHidden: Bool
}

public enum WindowsReader {
    private static let patience: Float = 0.3
    private static let mostPerApp = 40

    /// Every one but ourselves. On the main thread.
    public static func apps() -> [OpenApp] {
        NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() && !$0.isTerminated }.map {
            OpenApp(process: $0.processIdentifier, bundle: $0.bundleIdentifier ?? "", name: String(($0.localizedName ?? "App").prefix(60)), isHidden: $0.isHidden)
        }
    }

    /// The window list at one moment.
    public struct Listed: Sendable {
        /// Each app's windows of the ordinary level, front to back.
        public var windows: [pid_t: [AppWindow]] = [:]
        /// Their places from the front, those on screen.
        public var depth: [Int: Int] = [:]
        public var desktops: [Int: Set<Int>] = [:]

        /// The window in front of an app, or of all of them.
        public func front(of process: pid_t) -> Int? {
            windows[process]?.filter { depth[$0.id] != nil }.min { depth[$0.id, default: .max] < depth[$1.id, default: .max] }?.id
        }
    }

    private static func entries(_ options: CGWindowListOption) -> [(id: Int, process: pid_t, frame: CGRect, onScreen: Bool)] {
        (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { entry in
            guard entry[kCGWindowLayer as String] as? Int == 0, entry[kCGWindowAlpha as String] as? Double ?? 1 > 0,
                  let id = entry[kCGWindowNumber as String] as? Int, let process = entry[kCGWindowOwnerPID as String] as? pid_t, process != getpid(),
                  let frame = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }),
                  // Stage Manager shrinks the windows in its strip to some 66 × 82 points.
                  frame.width >= 40, frame.height >= 40 else { return nil }
            return (id, process, frame, entry[kCGWindowIsOnscreen as String] as? Bool == true)
        }
    }

    public static func listed() -> Listed {
        var listed = Listed()
        for entry in entries([.optionAll, .excludeDesktopElements]) {
            listed.windows[entry.process, default: []].append(AppWindow(id: entry.id, title: nil, frame: entry.frame, onScreen: entry.onScreen))
        }
        // Only the list of what is on screen is sure to go from front to back.
        for (at, entry) in entries([.optionOnScreenOnly, .excludeDesktopElements]).enumerated() { listed.depth[entry.id] = at }
        for (process, windows) in listed.windows {
            listed.windows[process] = windows.enumerated().sorted { (listed.depth[$0.element.id] ?? .max, $0.offset) < (listed.depth[$1.element.id] ?? .max, $1.offset) }.map(\.element)
        }
        listed.desktops = DesktopsWatch.windows()
        return listed
    }

    /// One app's windows. Off the main thread: an app that doesn't answer takes a while.
    public static func read(_ app: OpenApp, _ listed: Listed) -> [OpenWindow] {
        let element = AXUIElementCreateApplication(app.process)
        AXUIElementSetMessagingTimeout(element, patience)
        var told: [(ref: AppWindowRef, title: String, frame: CGRect, minimised: Bool)] = []
        for window in axChildren(element, kAXWindowsAttribute as String).prefix(mostPerApp) {
            AXUIElementSetMessagingTimeout(window, patience)
            guard let subrole = axString(window, kAXSubroleAttribute as String), [kAXStandardWindowSubrole, kAXDialogSubrole].contains(subrole),
                  let frame = axFrame(window) else { continue }
            told.append((AppWindowRef(window), String((axString(window, kAXTitleAttribute as String) ?? "").prefix(200)), frame,
                         flag(window, kAXMinimizedAttribute as String)))
        }
        guard !told.isEmpty else { return [] }
        let entries = listed.windows[app.process] ?? [], onScreen = Set(listed.depth.keys)
        let numbers = WindowMatch.numbers(of: told.map { ($0.title, $0.frame) }, in: entries)
        return told.indices.compactMap { at in
            let one = told[at], number = numbers[at]
            if let number, !one.minimised, !app.isHidden, WindowMatch.isElsewhere(number, onScreen: onScreen, desktops: listed.desktops) { return nil }
            let there = number.flatMap { number in entries.first { $0.id == number } }
            let inPlace = !one.minimised && !app.isHidden && there.map { $0.onScreen && abs($0.frame.width - one.frame.width) <= 2 && abs($0.frame.height - one.frame.height) <= 2 } == true
            return OpenWindow(key: number ?? -(Int(CFHash(one.ref.element) % 1_000_000_000) + 1), number: number, process: app.process, bundle: app.bundle,
                              app: app.name, title: one.title, frame: one.frame, isMinimised: one.minimised, isHidden: app.isHidden, ref: one.ref,
                              depth: number.flatMap { listed.depth[$0] }, isInPlace: inPlace)
        }
    }

    /// All of them, apps side by side. `some` is told on the main thread as each app answers, with all there is so far, and
    /// whether that was the last.
    public static func gather(_ apps: [OpenApp], _ listed: Listed, some: @escaping @MainActor ([OpenWindow], _ done: Bool) -> Void) {
        let gathered = Gathered(left: apps.count)
        guard !apps.isEmpty else { return DispatchQueue.main.async { MainActor.assumeIsolated { some([], true) } } }
        for app in apps {
            DispatchQueue.global(qos: .userInteractive).async {
                let found = read(app, listed)
                let (all, done) = gathered.add(found)
                DispatchQueue.main.async { MainActor.assumeIsolated { some(all, done) } }
            }
        }
    }

    private final class Gathered: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [OpenWindow] = [], left: Int

        init(left: Int) { self.left = left }

        func add(_ found: [OpenWindow]) -> ([OpenWindow], Bool) {
            lock.lock()
            defer { lock.unlock() }
            all += found
            left -= 1
            return (all, left == 0)
        }
    }

    private static func flag(_ window: AXUIElement, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(window, attribute as CFString, &value) == .success && (value as? Bool) == true
    }
}
