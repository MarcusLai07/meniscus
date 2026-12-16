// watch: logs what the menu bar tells us as it changes. Read-only.
//
// Usage: watch [seconds]   (default 60)
//
// 1. Subscribes to Accessibility notifications on every app that has status
//    items (the app, its extras bar and each item), and prints each one with a
//    timestamp. Run it, then switch apps, open and quit one, and watch.
// 2. On every app switch, polls where the new app's menus end every 10 ms for a
//    second, and prints when the value changed, to see how soon it can be trusted.
//
// Nothing is pressed, moved or hidden, and no permission is requested.

import AppKit
import ApplicationServices
import MeniscusAX

setbuf(stdout, nil)
// A command-line tool may not get workspace notifications unless it has an NSApplication.
let application = NSApplication.shared
application.setActivationPolicy(.prohibited)

guard AXIsProcessTrusted() else {
    print("Accessibility is not allowed for this process; nothing to watch.")
    exit(1)
}

let duration = Double(CommandLine.arguments.dropFirst().first { !$0.hasPrefix("--") } ?? "") ?? 60
let logFrames = CommandLine.arguments.contains("--frames")
let start = Date()

let clock: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f
}()

/// Wall-clock time, so lines from other tools can be lined up with these.
func stamp() -> String { clock.string(from: Date()) }

func describe(_ element: AXUIElement) -> String {
    var pid: pid_t = 0
    AXUIElementGetPid(element, &pid)
    let app = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
    let role = axString(element, kAXRoleAttribute as String) ?? "?"
    var label = axString(element, kAXIdentifierAttribute as String) ?? axString(element, kAXTitleAttribute as String) ?? ""
    if label.isEmpty, let inner = axChildren(element).first {
        label = axString(inner, kAXIdentifierAttribute as String) ?? axString(inner, kAXTitleAttribute as String) ?? ""
    }
    let frame = axFrame(element).map { " x \(Int($0.minX))–\(Int($0.maxX))" } ?? ""
    return "\(app) \(role) \(label)\(frame)"
}

var eventCounts: [String: Int] = [:]

let callback: AXObserverCallback = { _, element, notification, _ in
    let name = notification as String
    eventCounts[name, default: 0] += 1
    print("\(stamp())  \(name)  \(describe(element))")
}

// MARK: Registration

var observers: [pid_t: AXObserver] = [:]
var registered: [String: Int] = [:]
var failed: [String: Set<Int32>] = [:]
var seen = Set<String>()
var refusals = Set<String>()

func add(_ observer: AXObserver, _ element: AXUIElement, _ names: [String]) {
    for name in names {
        let result = AXObserverAddNotification(observer, element, name as CFString, nil)
        switch result {
        case .success: registered[name, default: 0] += 1
        case .notificationAlreadyRegistered: break
        default:
            failed[name, default: []].insert(result.rawValue)
            let key = "\(name) \(describe(element))"
            if refusals.insert(key).inserted { print("\(stamp())  refused \(key) (code \(result.rawValue))") }
        }
    }
}

func observer(for pid: pid_t) -> AXObserver? {
    if let existing = observers[pid] { return existing }
    var created: AXObserver?
    guard AXObserverCreate(pid, callback, &created) == .success, let created else { return nil }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(created), .defaultMode)
    observers[pid] = created
    return created
}

func registerAll() {
    for app in NSWorkspace.shared.runningApplications {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2)
        guard let extras = axElement(element, "AXExtrasMenuBar"),
              let observer = observer(for: app.processIdentifier)
        else { continue }
        let key = "\(app.processIdentifier)"
        if seen.insert(key).inserted {
            print("\(stamp())  watching \(app.localizedName ?? key) (\(axChildren(extras).count) items)")
        }
        add(observer, element, [kAXCreatedNotification, kAXUIElementDestroyedNotification, kAXLayoutChangedNotification] as [String])
        add(observer, extras, [
            kAXCreatedNotification, kAXUIElementDestroyedNotification, kAXLayoutChangedNotification,
            kAXMovedNotification, kAXResizedNotification,
        ] as [String])
        for child in axChildren(extras) {
            add(observer, child, [
                kAXMovedNotification, kAXResizedNotification, kAXUIElementDestroyedNotification,
                kAXValueChangedNotification, kAXTitleChangedNotification,
            ] as [String])
        }
    }
}

registerAll()
// New apps and items appear later, so look again now and then.
let rescan = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in registerAll() }

// MARK: Item frames (with --frames): what actually moves, and how soon

var lastFrames: [String: CGRect] = [:]
func currentFrames() -> [String: CGRect] {
    var frames: [String: CGRect] = [:]
    for pid in observers.keys {
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.1)
        guard let extras = axElement(element, "AXExtrasMenuBar") else { continue }
        let name = NSRunningApplication(processIdentifier: pid)?.localizedName ?? "pid \(pid)"
        for (index, child) in axChildren(extras).enumerated() {
            if let frame = axFrame(child) { frames["\(name)#\(index)"] = frame }
        }
    }
    return frames
}
func span(_ r: CGRect) -> String { "x \(Int(r.minX))–\(Int(r.maxX))" }
var pollFrames: Timer?
if logFrames {
    lastFrames = currentFrames()
    pollFrames = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
        let now = currentFrames()
        for (key, frame) in now where lastFrames[key] != frame {
            print("\(stamp())  FRAME \(key): \(lastFrames[key].map(span) ?? "new") -> \(span(frame))")
        }
        for key in lastFrames.keys where now[key] == nil { print("\(stamp())  FRAME \(key): gone") }
        lastFrames = now
    }
}

// MARK: App switches: when do the front app's menus read true?

let workspace = NSWorkspace.shared.notificationCenter
workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
    guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
    let began = Date()
    let name = app.localizedName ?? "pid \(app.processIdentifier)"
    var last = axMenusEnd(pid: app.processIdentifier)
    print("\(stamp())  ACTIVATED \(name): menus end at \(last.map { String(Int($0)) } ?? "unreadable")")
    var ticks = 0
    Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { timer in
        ticks += 1
        let now = axMenusEnd(pid: app.processIdentifier)
        if now != last {
            let ms = Int(Date().timeIntervalSince(began) * 1000)
            print("\(stamp())  MENUS \(name): \(last.map { String(Int($0)) } ?? "nil") -> \(now.map { String(Int($0)) } ?? "nil") after \(ms) ms")
            last = now
        }
        if ticks >= 100 { timer.invalidate() }
    }
}

// Fallback: poll the front app, to tell "no switch happened" from "the
// notification never arrived".
var lastFront = NSWorkspace.shared.frontmostApplication?.processIdentifier
let pollFront = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in
    let now = NSWorkspace.shared.frontmostApplication
    if now?.processIdentifier != lastFront {
        lastFront = now?.processIdentifier
        print("\(stamp())  FRONT (poll) -> \(now?.localizedName ?? "?")")
    }
}

print("watching for \(Int(duration)) s. Switch between a few apps, open or quit one.")
RunLoop.main.run(until: Date(timeIntervalSinceNow: duration))
rescan.invalidate()
pollFront.invalidate()
pollFrames?.invalidate()

print("\n== summary ==")
print("observers: \(observers.count) apps")
print("registered: \(registered.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: ", "))")
if !failed.isEmpty {
    print("refused: \(failed.sorted { $0.key < $1.key }.map { "\($0.key) codes \($0.value.sorted())" }.joined(separator: "; "))")
}
print("events: \(eventCounts.sorted { $0.key < $1.key }.map { "\($0.key)×\($0.value)" }.joined(separator: ", "))")
