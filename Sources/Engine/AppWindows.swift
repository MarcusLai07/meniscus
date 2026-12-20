// Other apps' windows through Accessibility and the window list (docs/DOCK.md, "Windows kept clear" and "Previews"): told when one
// opens, moves or changes its size, and read, put somewhere and brought to the front (research/022 C).

import AppKit
import BarModel
import MeniscusAX

/// A window, as Accessibility knows it.
public struct AppWindowRef: Hashable, @unchecked Sendable {
    public let element: AXUIElement

    public init(_ element: AXUIElement) { self.element = element }

    public static func == (one: AppWindowRef, other: AppWindowRef) -> Bool { CFEqual(one.element, other.element) }
    public func hash(into hasher: inout Hasher) { hasher.combine(CFHash(element)) }
}

public enum AppWindows {
    /// How long an app may take to answer about its windows.
    private static let patience: Float = 0.3

    public enum Place: Equatable {
        case at(CGRect)
        /// Not one that may be moved, now or ever: minimised, in full screen, a palette.
        case fixed
        /// Its app doesn't answer, or not in time.
        case silent
        case closed
    }

    /// Where it is, if it is a window that may be moved: an ordinary one or a dialog, neither minimised nor in full screen.
    public static func place(_ window: AppWindowRef) -> Place {
        AXUIElementSetMessagingTimeout(window.element, patience)
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(window.element, kAXSubroleAttribute as CFString, &value) {
        case .success: break
        case .cannotComplete: return .silent
        case .invalidUIElement: return .closed
        default: return .fixed
        }
        guard let subrole = value as? String, [kAXStandardWindowSubrole, kAXDialogSubrole].contains(subrole),
              !flag(window, "AXFullScreen"), !flag(window, kAXMinimizedAttribute as String) else { return .fixed }
        return axFrame(window.element).map(Place.at) ?? .silent
    }

    public static func frame(_ window: AppWindowRef) -> CGRect? {
        if case let .at(frame) = place(window) { frame } else { nil }
    }

    /// Puts it there, and where it is then: some have a smallest size, or none but one.
    @discardableResult public static func put(_ window: AppWindowRef, at frame: CGRect) -> CGRect? {
        AXUIElementSetMessagingTimeout(window.element, patience)
        guard let now = axFrame(window.element) else { return nil }
        var point = frame.origin, size = frame.size
        let place = AXValueCreate(.cgPoint, &point), extent = AXValueCreate(.cgSize, &size)
        func set(_ attribute: String, _ value: AXValue?) { if let value { AXUIElementSetAttributeValue(window.element, attribute as CFString, value) } }
        // Its size before and after: an app may keep a window's size within the display it is on.
        let resized = abs(now.width - size.width) > 0.5 || abs(now.height - size.height) > 0.5
        if resized { set(kAXSizeAttribute as String, extent) }
        if abs(now.minX - point.x) > 0.5 || abs(now.minY - point.y) > 0.5 {
            set(kAXPositionAttribute as String, place)
            if resized { set(kAXSizeAttribute as String, extent) }
        }
        return axFrame(window.element)
    }

    /// In front of the app's others, and the app in front.
    public static func raise(_ window: AppWindowRef, of process: pid_t) {
        let app = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(app, patience)
        AXUIElementSetMessagingTimeout(window.element, patience)
        AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
        if AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue) != .success {
            NSRunningApplication(processIdentifier: process)?.activate(options: [])
        }
    }

    /// What Accessibility tells of an app's windows, front to back; on this desktop, or everywhere, as the app has it.
    private static func told(_ process: pid_t) -> [(window: AppWindowRef, title: String, frame: CGRect, minimised: Bool)] {
        let app = AXUIElementCreateApplication(process)
        AXUIElementSetMessagingTimeout(app, patience)
        return axChildren(app, kAXWindowsAttribute as String).compactMap { element in
            AXUIElementSetMessagingTimeout(element, patience)
            guard let frame = axFrame(element) else { return nil }
            let window = AppWindowRef(element)
            return (window, axString(element, kAXTitleAttribute as String) ?? "", frame, flag(window, kAXMinimizedAttribute as String))
        }
    }

    /// The windows a preview shows of an app, by their processes. Off the main thread: an app that doesn't answer takes a while.
    public static func shown(of app: String) -> [(window: AppWindow, process: pid_t)] {
        let copies = DockActions.running(app), desktops = DesktopsWatch.windows()
        var found: [(AppWindow, pid_t)] = []
        for copy in copies {
            let process = copy.processIdentifier, told = told(process), all = listed(process)
            var windows = AppWindow.shown(all, desktops: desktops, hidden: copy.isHidden, minimised: told.filter(\.minimised).map(\.frame))
            // Without Screen Recording the window list has no names. Accessibility has those of this desktop.
            let names = told.filter { !$0.minimised }.map { (title: $0.title, frame: $0.frame) }, asRead = windows
            for index in windows.indices where windows[index].title == nil {
                windows[index].title = AppWindow.index(of: windows[index].id, in: asRead, among: names).map { names[$0].title }
            }
            found += windows.map { ($0, process) }
        }
        return found
    }

    /// The same window through Accessibility; nil while it is on a desktop that doesn't show, or when it can't be told from others.
    public static func find(_ window: AppWindow, of process: pid_t) -> AppWindowRef? {
        let told = told(process).filter { !$0.minimised }
        // As they are now: it may have moved since its picture.
        let now = listed(process).filter { $0.onScreen || $0.id == window.id }.filter { $0.frame.width >= 100 && $0.frame.height >= 60 }
        return AppWindow.index(of: window.id, in: now, among: told.map { ($0.title, $0.frame) }).map { told[$0].window }
    }

    /// Everything the app has at the ordinary level, front to back.
    private static func listed(_ process: pid_t) -> [AppWindow] {
        let named = Capture.allowed
        return (CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { entry in
            guard entry[kCGWindowOwnerPID as String] as? pid_t == process, entry[kCGWindowLayer as String] as? Int == 0,
                  entry[kCGWindowAlpha as String] as? Double ?? 1 > 0, let id = entry[kCGWindowNumber as String] as? Int,
                  let frame = (entry[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return nil }
            return AppWindow(id: id, title: named ? entry[kCGWindowName as String] as? String ?? "" : nil, frame: frame,
                             onScreen: entry[kCGWindowIsOnscreen as String] as? Bool == true)
        }
    }

    private static func flag(_ window: AppWindowRef, _ attribute: String) -> Bool {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(window.element, attribute as CFString, &value) == .success && (value as? Bool) == true
    }
}

/// Hears from every app with a place in the Dock when a window of its opens, moves or changes its size. The end of a drag says
/// nothing (research/022 C).
public final class AppWindowsWatch {
    public enum Change: Sendable { case opened, moved, resized }

    /// On the main thread.
    public var onChange: (AppWindowRef, Change) -> Void = { _, _ in }

    private static let notices: [(name: String, change: Change)] = [
        (kAXWindowCreatedNotification, .opened), (kAXWindowMovedNotification, .moved), (kAXWindowResizedNotification, .resized),
    ]
    private var apps: NSKeyValueObservation?
    /// An app may get its place in the Dock long after it started.
    private var fronts: NSObjectProtocol?
    private var observers: [pid_t: AXObserver] = [:]
    /// Apps that are being asked, or were and refused for good.
    private var asked: Set<pid_t> = []
    /// An app that starts doesn't answer at once.
    private let queue = DispatchQueue(label: "meniscus.appwindows", qos: .utility)

    public init() {}

    public func start() {
        guard apps == nil else { return }
        apps = NSWorkspace.shared.observe(\.runningApplications, options: [.initial]) { [weak self] _, _ in DispatchQueue.main.async { self?.follow() } }
        fronts = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.follow() }
    }

    public func stop() {
        apps = nil
        if let fronts { NSWorkspace.shared.notificationCenter.removeObserver(fronts) }
        fronts = nil
        for observer in observers.values { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
        (observers, asked) = ([:], [])
    }

    private func follow() {
        guard apps != nil else { return }
        let now = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }.map(\.processIdentifier))
        for process in asked.subtracting(now) {
            if let observer = observers.removeValue(forKey: process) { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes) }
            asked.remove(process)
        }
        for process in now.subtracting(asked) {
            asked.insert(process)
            ask(process, waits: [0.5, 1.5, 4, 10])
        }
    }

    private func ask(_ process: pid_t, waits: [TimeInterval]) {
        // Unretained: the source is off the main run loop before we go.
        let own = Unmanaged.passUnretained(self).toOpaque()
        queue.async { [weak self] in
            var made: AXObserver?
            let app = AXUIElementCreateApplication(process)
            AXUIElementSetMessagingTimeout(app, 0.5)
            let heard: AXObserverCallback = { _, element, name, context in
                guard let context, let change = AppWindowsWatch.notices.first(where: { $0.name == name as String })?.change else { return }
                Unmanaged<AppWindowsWatch>.fromOpaque(context).takeUnretainedValue().onChange(AppWindowRef(element), change)
            }
            guard AXObserverCreate(process, heard, &made) == .success, let observer = made else { return }
            let answers = Self.notices.map { AXObserverAddNotification(observer, app, $0.name as CFString, own) }
            DispatchQueue.main.async {
                guard let self, self.apps != nil, self.asked.contains(process), self.observers[process] == nil else { return }
                if answers.allSatisfy({ $0 == .success || $0 == .notificationAlreadyRegistered }) {
                    self.observers[process] = observer
                    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
                } else if let wait = waits.first {
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                        guard let self, self.apps != nil, self.asked.contains(process) else { return }
                        self.ask(process, waits: Array(waits.dropFirst()))
                    }
                }
            }
        }
    }

    deinit { stop() }
}
