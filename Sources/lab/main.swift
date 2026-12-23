// lab: the second and third rounds of reversible experiments for the engine design
// (research/005 and 006). Some modes change focus or move the pointer for a moment.
//
//   lab displays    which display's bar Accessibility describes, with focus on each
//   lab clicktile   a tile over the Clock that takes clicks itself (not click-through)
//   lab menus NAME  press Battery, Control Center and the item of the app named NAME;
//                   time their menus opening and closing; listen for Accessibility events
//   lab menucover NAME  the same item under our cover; dismiss its menu with our tile
//   lab relocate N  tiles on every display while display N goes full screen: when and
//                   how the system moves them, and whether re-placing holds
//   lab cost        how long a full scan, a refresh and captures take
//   lab capture DIR what capturing the bar shows on the bar, and the bar's own window alone
//   lab changes SECONDS   how often each item's picture changes by itself
//   lab notch       tiles across the notch and just below the bar
//   lab mission     tiles while Mission Control is open
//   lab slowapps    which apps answer the extras-bar question slowly
//   lab autohide, lab autohidetiming   with the bar set to hide automatically: tiles,
//                   signals, and the bar window's slide frame by frame
//   lab statusitem SECONDS   hold a status item (run from a test app bundle)
//   lab music DIR     one YouTube Music page that plays and is browsed
//   lab statusitems, lab order   test items, and moving one with a Command-drag
//   lab overflow    expand and collapse the system overflow on the notched display
//   lab appmenus    E12: the "⋯" button's questions, on the menus of our own test app
//                   (lab menutarget, started by appmenus): read, open, keys, close, Help
//                   search, shortcuts under the cover, a menu of our own
//
// Every mode removes what it made and puts the pointer and focus back.

import AppKit
import ApplicationServices
import MeniscusAX
import ScreenCaptureKit

setbuf(stdout, nil)
let stampFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f
}()
func log(_ text: String) { print("\(stampFormat.string(from: Date()))  \(text)") }
func after(_ seconds: Double, _ body: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body)
}
func ms(_ since: Date) -> Int { Int(Date().timeIntervalSince(since) * 1000) }
let shots = NSTemporaryDirectory() + "meniscus-shots"
try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)

// Coordinates: Accessibility and the window list are top-left based on the primary
// display; AppKit is bottom-left based.
var primaryHeight: CGFloat { NSScreen.screens[0].frame.maxY }
func toAppKit(_ r: CGRect) -> NSRect { NSRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height) }
func toCG(_ r: NSRect) -> CGRect { CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height) }
func barRect(_ s: NSScreen) -> CGRect {
    let height = s.frame.maxY - s.visibleFrame.maxY
    return CGRect(x: s.frame.minX, y: primaryHeight - s.frame.maxY, width: s.frame.width, height: height)
}
func screenOf(_ r: CGRect) -> String {
    let p = NSPoint(x: r.midX, y: primaryHeight - r.midY)
    return NSScreen.screens.first { NSPointInRect(p, $0.frame) }?.localizedName ?? "no screen"
}
func short(_ r: CGRect) -> String { "x \(Int(r.minX))–\(Int(r.maxX)) y \(Int(r.minY)) h \(Int(r.height))" }
func frontName() -> String { NSWorkspace.shared.frontmostApplication?.localizedName ?? "?" }

func shot(_ name: String, _ r: CGRect) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-R\(Int(r.minX)),\(Int(r.minY)),\(Int(r.width)),\(Int(r.height))", "\(shots)/\(name).png"]
    try? p.run()
    p.waitUntilExit()
}
func shotBars(_ name: String, extra: CGFloat = 10) {
    for (i, s) in NSScreen.screens.enumerated() {
        var r = barRect(s)
        r.size.height += extra
        shot("\(name)-screen\(i)", r)
    }
}

struct BarItem {
    let app: String
    let pid: pid_t
    let element: AXUIElement
    let inner: AXUIElement?
    let frame: CGRect
    let ident: String
}

func scanItems(timeout: Float = 0.25) -> (items: [BarItem], appsAsked: Int) {
    var out: [BarItem] = []
    var asked = 0
    for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited || app.bundleIdentifier == "com.apple.MenuBarAgent" {
        asked += 1
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, timeout)
        guard let extras = axElement(element, "AXExtrasMenuBar") else { continue }
        for child in axChildren(extras) {
            guard let frame = axFrame(child) else { continue }
            let inner = app.bundleIdentifier == "com.apple.MenuBarAgent" ? axChildren(child).first : nil
            let ident = inner.flatMap { axString($0, kAXIdentifierAttribute as String) }
                ?? axString(child, kAXIdentifierAttribute as String) ?? ""
            out.append(BarItem(app: app.localizedName ?? "?", pid: app.processIdentifier, element: child, inner: inner, frame: frame, ident: ident))
        }
    }
    return (out.sorted { $0.frame.minX < $1.frame.minX }, asked)
}
func appleItem(_ id: String) -> BarItem? { scanItems().items.first { $0.ident == "com.apple.menuextra.\(id)" } }

struct WindowInfo: CustomStringConvertible {
    let owner: String
    let layer: Int
    let bounds: CGRect
    let name: String
    var description: String { "[\(owner)] layer \(layer) \(short(bounds)) w \(Int(bounds.width)) \"\(name)\" on \(screenOf(bounds))" }
}
func windowList() -> [Int: WindowInfo] {
    let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
    var out: [Int: WindowInfo] = [:]
    for w in list {
        let id = w[kCGWindowNumber as String] as? Int ?? 0
        let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        out[id] = WindowInfo(owner: w[kCGWindowOwnerName as String] as? String ?? "?", layer: w[kCGWindowLayer as String] as? Int ?? 0, bounds: b, name: w[kCGWindowName as String] as? String ?? "")
    }
    return out
}

var tileCanBecomeKey = false
final class Tile: NSPanel {
    override var canBecomeKey: Bool { tileCanBecomeKey }
    override var canBecomeMain: Bool { false }
}
var keep: [AnyObject] = []
func tile(_ r: CGRect, _ color: NSColor, level: Int = 26, clickThrough: Bool = true) -> Tile {
    let p = Tile(contentRect: toAppKit(r), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = NSWindow.Level(rawValue: level)
    p.backgroundColor = color
    p.isOpaque = true
    p.hasShadow = false
    p.ignoresMouseEvents = clickThrough
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    p.orderFrontRegardless()
    p.setFrame(toAppKit(r), display: true)
    keep.append(p)
    return p
}
let red = NSColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1)
let green = NSColor(red: 0.2, green: 0.75, blue: 0.4, alpha: 1)

func mouse(_ type: CGEventType, _ p: CGPoint) {
    CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
}
func pointer() -> CGPoint { CGEvent(source: nil)?.location ?? .zero }

func observe(pid: pid_t, label: String, _ notes: [String]) -> AXObserver? {
    let callback: AXObserverCallback = { _, element, note, _ in
        let role = axString(element, kAXRoleAttribute as String) ?? "?"
        log("    AX \(note) (\(role))")
    }
    var observer: AXObserver?
    guard AXObserverCreate(pid, callback, &observer) == .success, let observer else { return nil }
    let app = AXUIElementCreateApplication(pid)
    var accepted: [String] = []
    for note in notes {
        let r = AXObserverAddNotification(observer, app, note as CFString, nil)
        accepted.append("\(note.replacingOccurrences(of: "AX", with: "")) \(r == .success ? "ok" : "\(r.rawValue)")")
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    log("  observing \(label): \(accepted.joined(separator: ", "))")
    return observer
}

let mode = CommandLine.arguments.dropFirst().first ?? ""
let application = NSApplication.shared
application.setActivationPolicy(.accessory)

switch mode {
case "displays":
    let previous = NSWorkspace.shared.frontmostApplication
    func dump(_ label: String) {
        let items = scanItems().items
        let groups = Dictionary(grouping: items) { screenOf($0.frame) }.map { "\($0.key): \($0.value.count)" }
        log("\(label): front \(frontName()); \(items.count) items by screen \(groups)")
        if let clock = items.first(where: { $0.ident.hasSuffix("clock") }) { log("  Clock \(short(clock.frame)) on \(screenOf(clock.frame))") }
        if let first = items.first { log("  leftmost item [\(first.app)] \(short(first.frame))") }
        if let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier,
           let bar = axElement(AXUIElementCreateApplication(pid), kAXMenuBarAttribute as String) {
            let frames = axChildren(bar).compactMap { axFrame($0) }
            if let a = frames.first, let b = frames.last { log("  front app's menus \(short(a.union(b))) on \(screenOf(a))") }
        }
    }
    dump("start")
    shotBars("displays-start")
    application.setActivationPolicy(.regular)
    var windows: [NSWindow] = []
    for (i, s) in NSScreen.screens.enumerated() {
        after(1 + Double(i) * 2.5) {
            let w = NSWindow(contentRect: NSRect(x: s.frame.minX + 200, y: s.frame.minY + 200, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
            w.title = "lab on \(s.localizedName)"
            w.isReleasedWhenClosed = false
            w.makeKeyAndOrderFront(nil)
            w.setFrameOrigin(NSPoint(x: s.frame.minX + 200, y: s.frame.minY + 200))
            application.activate(ignoringOtherApps: true)
            windows.append(w)
            after(1.3) { dump("focus on screen \(i) (\(s.localizedName))"); shotBars("displays-focus\(i)") }
        }
    }
    after(1 + Double(NSScreen.screens.count) * 2.5 + 0.5) {
        windows.forEach { $0.close() }
        previous?.activate()
        after(0.8) { dump("focus given back"); exit(0) }
    }

case "clicktile":
    final class ClickView: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { log("  tile got mouseDown (app active: \(NSApp.isActive))") }
        override func mouseUp(with event: NSEvent) { log("  tile got mouseUp") }
        override func mouseEntered(with event: NSEvent) { log("  tile got mouseEntered") }
        override func mouseExited(with event: NSEvent) { log("  tile got mouseExited") }
        override func updateTrackingAreas() {
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        }
    }
    guard let clock = appleItem("clock") else { log("no Clock"); exit(1) }
    // lab clicktile [key | prohibited]: variants in how the tile may take the click
    let variant = CommandLine.arguments.dropFirst(2).first ?? "default"
    if variant == "key" { tileCanBecomeKey = true }
    if variant == "prohibited" { application.setActivationPolicy(.prohibited) }
    log("variant: \(variant)")
    let panel = tile(clock.frame, red, clickThrough: false)
    let view = ClickView(frame: panel.contentView?.bounds ?? .zero)
    panel.contentView = view
    view.updateTrackingAreas()
    let saved = pointer()
    let centre = CGPoint(x: clock.frame.midX, y: clock.frame.midY)
    let frontBefore = frontName()
    log("tile over the Clock \(short(clock.frame)); front \(frontBefore); Notification Center windows \(windowList().values.filter { $0.owner == "Notification Center" }.count)")
    after(0.5) { log("move pointer onto tile"); mouse(.mouseMoved, centre) }
    after(1.0) { log("click"); mouse(.leftMouseDown, centre) }
    after(1.06) { mouse(.leftMouseUp, centre) }
    after(1.8) {
        log("after click: front \(frontName()); Notification Center windows \(windowList().values.filter { $0.owner == "Notification Center" }.count)")
        mouse(.mouseMoved, saved)
    }
    after(2.3) { log("pointer back at \(pointer())"); exit(0) }

case "menus":
    var observers: [AXObserver] = []
    let notes = [kAXMenuOpenedNotification, kAXMenuClosedNotification, kAXWindowCreatedNotification, kAXCreatedNotification, kAXUIElementDestroyedNotification] as [String]
    func pressAndWatch(_ label: String, _ element: AXUIElement, then next: @escaping () -> Void) {
        let before = windowList()
        let t0 = Date()
        let front0 = frontName()
        let r = AXUIElementPerformAction(element, kAXPressAction as CFString)
        log("\(label): press -> \(r.rawValue); front before \(front0)")
        var open: Set<Int> = []
        var ticks = 0
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { timer in
            ticks += 1
            let now = windowList()
            for (id, w) in now where before[id] == nil && !open.contains(id) && ticks <= 50 {
                open.insert(id)
                log("  +\(ms(t0)) ms NEW \(id) \(w)")
            }
            if ticks == 50 {
                log("  front after press: \(frontName()); open \(open.count)")
                log("  second press -> \(AXUIElementPerformAction(element, kAXPressAction as CFString).rawValue)")
            }
            if ticks > 50 {
                for id in open where now[id] == nil {
                    log("  +\(ms(t0)) ms GONE \(id)")
                    open.remove(id)
                }
            }
            if ticks == 90 {
                timer.invalidate()
                log("  still open after second press: \(open.count); front \(frontName())")
                after(0.5, next)
            }
        }
    }
    // lab menus NAME: NAME is part of the name of the app whose item to press third
    let thirdParty = CommandLine.arguments.dropFirst(2).first ?? ""
    let thirdPartyBundle = NSWorkspace.shared.runningApplications.first { !thirdParty.isEmpty && ($0.localizedName ?? "").contains(thirdParty) }?.bundleIdentifier ?? ""
    for bundle in ["com.apple.MenuBarAgent", "com.apple.controlcenter", thirdPartyBundle] where !bundle.isEmpty {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first,
           let o = observe(pid: app.processIdentifier, label: app.localizedName ?? bundle, notes) { observers.append(o) }
    }
    keep.append(observers as AnyObject)
    let items = scanItems().items
    var steps: [(String, AXUIElement)] = []
    if let b = items.first(where: { $0.ident.hasSuffix("battery") }) { steps.append(("Battery", b.inner ?? b.element)) }
    if let c = items.first(where: { $0.ident.hasSuffix("controlcenter") }) { steps.append(("Control Center", c.inner ?? c.element)) }
    if !thirdParty.isEmpty, let n = items.first(where: { $0.app.contains(thirdParty) }) { steps.append(("third-party item", n.element)) }
    func run(_ i: Int) {
        guard i < steps.count else { log("done"); exit(0) }
        pressAndWatch(steps[i].0, steps[i].1) { run(i + 1) }
    }
    after(0.5) { run(0) }

case "menucover":
    // lab menucover: E1 redone. Cover a third-party item, press it from a background
    // queue with a short timeout, see where its menu opens, then dismiss the menu with
    // a click on a tile of our own (background-only app, so focus never moves).
    application.setActivationPolicy(.prohibited)
    final class Catcher: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { log("  catcher tile got mouseDown") }
    }
    // lab menucover NAME: NAME is part of the name of the app whose item to press
    let wanted = CommandLine.arguments.dropFirst(2).first ?? ""
    guard !wanted.isEmpty, let item = scanItems().items.first(where: { $0.app.contains(wanted) }) else { log("usage: lab menucover NAME (an app with a status item)"); exit(1) }
    let cover = tile(item.frame, red)
    let bar = barRect(NSScreen.screens[0])
    let catcherRect = CGRect(x: 1650, y: bar.minY, width: 100, height: bar.height)
    let catcher = tile(catcherRect, green, clickThrough: false)
    catcher.contentView = Catcher(frame: catcher.contentView?.bounds ?? .zero)
    let owner = item.app
    func menus() -> [Int: WindowInfo] { windowList().filter { $0.value.owner == owner && $0.value.layer == 101 } }
    log("item \(short(item.frame)) covered: \(short(toCG(cover.frame))); menus open before: \(menus().count)")
    let t0 = Date()
    AXUIElementSetMessagingTimeout(item.element, 0.2)
    DispatchQueue.global().async {
        let r = AXUIElementPerformAction(item.element, kAXPressAction as CFString)
        DispatchQueue.main.async { log("  press returned \(r.rawValue) after \(ms(t0)) ms") }
    }
    var opened = false
    Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
        if !opened, let m = menus().first {
            opened = true
            timer.invalidate()
            log("  +\(ms(t0)) ms menu window \(m.value)")
        }
        if ms(t0) > 3000 { timer.invalidate(); log("  no menu within 3 s") }
    }
    after(1.5) { shot("menucover", CGRect(x: 1600, y: 0, width: 960, height: 320)) }
    let home = pointer()
    let centre = CGPoint(x: catcherRect.midX, y: catcherRect.midY)
    after(2.0) {
        log("click our catcher tile to dismiss")
        mouse(.mouseMoved, centre)
        usleep(60_000)
        mouse(.leftMouseDown, centre)
        usleep(50_000)
        mouse(.leftMouseUp, centre)
    }
    after(2.8) {
        mouse(.mouseMoved, home)
        log("menus open after dismiss click: \(menus().count); front \(frontName())")
        shot("menucover-after", CGRect(x: 1600, y: 0, width: 960, height: 320))
        exit(0)
    }

case "slowapps":
    // lab slowapps: which apps answer the extras-bar question slowly
    var worst: [String: Double] = [:]
    for _ in 0..<12 {
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            let element = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(element, 0.25)
            let t = Date()
            _ = axElement(element, "AXExtrasMenuBar")
            let took = Date().timeIntervalSince(t) * 1000
            let name = app.localizedName ?? "?"
            worst[name] = max(worst[name] ?? 0, took)
        }
    }
    for (name, took) in worst.sorted(by: { $0.value > $1.value }).prefix(6) { log("\(name): worst \(Int(took)) ms") }
    exit(0)

case "statusitem":
    // lab statusitem SECONDS: hold a status item of our own (for E2, run from a test app
    // bundle in /Applications), logging whether it is visible.
    let seconds = Double(CommandLine.arguments.dropFirst(2).first ?? "60") ?? 60
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.title = "◆meniscus"
    keep.append(item)
    log("status item made; holding \(Int(seconds)) s")
    Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
        let frame = item.button?.window?.frame ?? .zero
        log("  isVisible \(item.isVisible), window visible \(item.button?.window?.isVisible ?? false), frame \(short(toCG(frame)))")
    }
    after(seconds) { NSStatusBar.system.removeStatusItem(item); log("removed"); exit(0) }

case "statusitems":
    // lab statusitems LETTER COUNT SECONDS: hold a few status items (run from a test app
    // bundle), titled LETTER1, LETTER2, ..., each with a one-entry menu. For `lab order`.
    let arguments = Array(CommandLine.arguments.dropFirst(2))
    let letter = arguments.first ?? "A"
    var held: [NSStatusItem] = []
    for number in 1...(Int(arguments.dropFirst().first ?? "2") ?? 2) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "lab-\(letter)\(number)"
        item.button?.title = "\(letter)\(number)"
        let menu = NSMenu()
        menu.addItem(withTitle: "Menu of \(letter)\(number)", action: nil, keyEquivalent: "")
        item.menu = menu
        held.append(item)
    }
    keep.append(contentsOf: held)
    after(Double(arguments.dropFirst(2).first ?? "60") ?? 60) { exit(0) }

case "order":
    // lab order ITEM before|after ITEM [steps] [ms] [lead ms] [hold ms]: one Command-drag of a test item past
    // another item, posted as ordinary mouse events, then what Accessibility says.
    // lab order list: the items from left to right. Others' items are named by number only,
    // and this never drags one.
    let arguments = Array(CommandLine.arguments.dropFirst(2))
    func title(_ item: BarItem) -> String { axString(item.element, kAXTitleAttribute as String) ?? "" }
    func isTest(_ item: BarItem) -> Bool {
        NSRunningApplication(processIdentifier: item.pid)?.bundleIdentifier?.hasPrefix("com.marcuslai.fluidprobe") == true
    }
    /// Names that stay the same across a drag: an item's owner, identifier and width.
    var numbers: [String: Int] = [:]
    func name(_ item: BarItem) -> String {
        if isTest(item) { return title(item) }
        if item.ident.hasPrefix("com.apple.menuextra.") { return item.ident.replacingOccurrences(of: "com.apple.menuextra.", with: "") }
        let key = "\(item.pid)|\(item.ident)|\(Int(item.frame.width))"
        if numbers[key] == nil { numbers[key] = numbers.count + 1 }
        return "#\(numbers[key]!)"
    }
    func line(_ items: [BarItem]) -> String { items.map { "\(name($0)) \(Int($0.frame.minX))" }.joined(separator: ", ") }
    let before = scanItems().items
    if arguments.first == "overflow" {
        // lab order overflow: press the system's overflow indicator.
        guard let mark = before.first(where: { $0.ident.contains("overflow-indicator") }) else { log("no indicator"); exit(1) }
        AXUIElementPerformAction(mark.inner ?? mark.element, kAXPressAction as CFString)
        usleep(900_000)
        log(line(scanItems().items))
        exit(0)
    }
    log("\(before.count) items: \(line(before))")
    guard arguments.count >= 3, let moved = before.first(where: { isTest($0) && title($0) == arguments[0] }),
          let anchor = before.first(where: { name($0) == arguments[2] }) else { exit(arguments.first == "list" ? 0 : 1) }
    let steps = Int(arguments.dropFirst(3).first ?? "8") ?? 8
    let pause = UInt32((Double(arguments.dropFirst(4).first ?? "12") ?? 12) * 1000)
    let lead = UInt32((Double(arguments.dropFirst(5).first ?? "25") ?? 25) * 1000)
    let hold = UInt32((Double(arguments.dropFirst(6).first ?? "0") ?? 0) * 1000)
    let from = CGPoint(x: moved.frame.midX, y: moved.frame.midY)
    let toX = arguments[1] == "before" ? anchor.frame.minX + 2 : anchor.frame.maxX - 2
    let home = pointer()
    func send(_ type: CGEventType, _ point: CGPoint, _ flags: CGEventFlags) {
        let event = CGEvent(mouseEventSource: CGEventSource(stateID: .hidSystemState), mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
    }
    let start = Date()
    send(.mouseMoved, from, [])
    usleep(pause)
    send(.leftMouseDown, from, .maskCommand)
    usleep(lead)
    for step in 1...steps {
        send(.leftMouseDragged, CGPoint(x: from.x + (toX - from.x) * CGFloat(step) / CGFloat(steps), y: from.y), .maskCommand)
        usleep(pause)
    }
    if hold > 0 {
        usleep(hold)
    } else {
        // Wait until Accessibility has the item past the anchor.
        let arrived = Date()
        var seen: [String] = []
        while Date().timeIntervalSince(arrived) < 0.8 {
            guard let a = axFrame(moved.element), let b = axFrame(anchor.element) else { break }
            let text = "\(Int(a.minX)) beside \(Int(b.minX))"
            if seen.last?.hasSuffix(text) != true { seen.append("+\(ms(arrived)) ms \(text)") }
            if arguments[1] == "before" ? a.maxX <= b.minX + 4 : a.minX >= b.maxX - 4 { break }
            usleep(8000)
        }
        log("held \(ms(arrived)) ms: \(seen.joined(separator: "; "))")
    }
    send(.leftMouseUp, CGPoint(x: toX, y: from.y), .maskCommand)
    usleep(pause)
    CGWarpMouseCursorPosition(home)
    log("dragged \(Int(from.x)) to \(Int(toX)) in \(ms(start)) ms; pointer back")
    for wait in [0.1, 0.4, 1.0] {
        usleep(UInt32(wait * 1e6))
        log("  +\(ms(start)) ms: \(line(scanItems().items))")
    }
    exit(0)

case "autohide":
    // lab autohide: with "automatically hide the menu bar" on, what the bar, Accessibility
    // and our tiles do while it is hidden and when the pointer reveals it.
    application.setActivationPolicy(.prohibited)
    for s in NSScreen.screens {
        let top = primaryHeight - s.frame.maxY
        _ = tile(CGRect(x: s.frame.maxX - 420, y: top, width: 60, height: 30), red)
        _ = tile(CGRect(x: s.frame.maxX - 360, y: top, width: 60, height: 30), green, level: 24)
    }
    func state(_ label: String) {
        let bars = windowList().values.filter { $0.owner == "Window Server" && $0.name == "Menubar" }.map { short($0.bounds) }
        let gaps = NSScreen.screens.map { "\(Int($0.frame.maxY - $0.visibleFrame.maxY))" }
        let clock = scanItems().items.first { $0.ident.hasSuffix("clock") }
        log("\(label): Window Server bar windows on screen \(bars); visibleFrame top gaps \(gaps); Clock \(clock.map { short($0.frame) } ?? "none"); front \(frontName())")
    }
    let home = pointer()
    let top = CGPoint(x: 1500, y: 0)
    let away = CGPoint(x: 1500, y: 600)
    after(0.3) { mouse(.mouseMoved, away) }
    after(1.5) { state("hidden"); shotBars("autohide-hidden", extra: 30) }
    after(2.0) { log("pointer to the top edge"); mouse(.mouseMoved, top) }
    after(3.2) { state("revealed"); shotBars("autohide-revealed", extra: 30) }
    after(3.7) { log("pointer away"); mouse(.mouseMoved, away) }
    after(5.5) { state("hidden again"); mouse(.mouseMoved, home); exit(0) }

case "autohidetiming":
    // lab autohidetiming: poll the window list every 10 ms around a reveal and a hide,
    // logging the Window Server bar window's bounds as they change.
    application.setActivationPolicy(.prohibited)
    let home = pointer()
    var t0 = Date()
    var last = ""
    Timer.scheduledTimer(withTimeInterval: 0.01, repeats: true) { _ in
        let bars = windowList().values.filter { $0.owner == "Window Server" && $0.name == "Menubar" }.map { short($0.bounds) }.sorted().joined(separator: ", ")
        if bars != last { log("  +\(ms(t0)) ms bar windows: [\(bars)]"); last = bars }
    }
    after(0.2) { mouse(.mouseMoved, CGPoint(x: 1500, y: 600)) }
    after(1.2) { t0 = Date(); log("pointer to the top edge"); mouse(.mouseMoved, CGPoint(x: 1500, y: 0)) }
    after(3.0) { t0 = Date(); log("pointer away"); mouse(.mouseMoved, CGPoint(x: 1500, y: 600)) }
    after(5.0) { mouse(.mouseMoved, home); exit(0) }

case "overflow":
    // lab overflow: focus the notched display, find the system's overflow indicator,
    // expand it, see what Accessibility and the screen show, cover one revealed item,
    // wait, then collapse it again. Run with a full bar (Menubar quit).
    guard let builtIn = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) else { log("no notched display"); exit(1) }
    let previous = NSWorkspace.shared.frontmostApplication
    application.setActivationPolicy(.regular)
    let w = NSWindow(contentRect: NSRect(x: builtIn.frame.minX + 300, y: builtIn.frame.minY + 200, width: 400, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false
    w.title = "lab overflow"
    keep.append(w)
    w.makeKeyAndOrderFront(nil)
    w.setFrameOrigin(NSPoint(x: builtIn.frame.minX + 300, y: builtIn.frame.minY + 200))
    application.activate(ignoringOtherApps: true)
    var region = barRect(builtIn)
    region.size.height += 40
    func indicator(_ items: [BarItem]) -> BarItem? { items.first { $0.ident.contains("overflow-indicator") } }
    func describe(_ label: String) -> [BarItem] {
        let items = scanItems().items
        let mine = items.filter { screenOf($0.frame) == builtIn.localizedName }
        let ind = indicator(items)
        log("\(label): front \(frontName()); \(items.count) items, \(mine.count) on the built-in; indicator \(ind.map { "\($0.ident) \(short($0.frame))" } ?? "none")")
        log("  built-in items: " + mine.map { "\($0.app == "MenuBarAgent" ? $0.ident.replacingOccurrences(of: "com.apple.menuextra.", with: "") : $0.app) \(Int($0.frame.minX))" }.joined(separator: ", "))
        return items
    }
    var before: [BarItem] = []
    after(1.5) {
        before = describe("collapsed")
        shot("overflow-collapsed", region)
        guard let ind = indicator(before) else { log("no indicator: bar not full on this display"); return }
        log("press indicator -> \(AXUIElementPerformAction(ind.inner ?? ind.element, kAXPressAction as CFString).rawValue)")
    }
    after(3.0) {
        let expanded = describe("expanded")
        let known = Set(before.map { "\($0.app)|\($0.ident)|\(Int($0.frame.width))" })
        let revealed = expanded.filter { !known.contains("\($0.app)|\($0.ident)|\(Int($0.frame.width))") }
        log("  revealed by expanding: " + revealed.map { "\($0.app) \(short($0.frame))" }.joined(separator: "; "))
        shot("overflow-expanded", region)
        if let first = revealed.first {
            _ = tile(first.frame, red)
            log("  covered \(first.app) at \(short(first.frame))")
            after(0.5) { shot("overflow-expanded-covered", region) }
        }
    }
    after(7.0) {
        let items = describe("4 s later")
        if let ind = indicator(items), ind.ident.hasSuffix("expanded") {
            log("collapse -> \(AXUIElementPerformAction(ind.inner ?? ind.element, kAXPressAction as CFString).rawValue)")
        }
    }
    after(8.5) {
        _ = describe("after collapsing")
        shot("overflow-final", region)
        w.close()
        previous?.activate()
        after(0.8) { log("focus back: \(frontName())"); exit(0) }
    }

case "relocate":
    let index = Int(CommandLine.arguments.dropFirst(2).first ?? "1") ?? 1
    let target = NSScreen.screens[index]
    let previous = NSWorkspace.shared.frontmostApplication
    application.setActivationPolicy(.regular)
    var t0 = Date()
    var tiles: [(panel: Tile, want: CGRect, name: String)] = []
    for s in NSScreen.screens {
        let bar = barRect(s)
        let want = CGRect(x: bar.maxX - 420, y: bar.minY, width: 60, height: bar.height)
        tiles.append((tile(want, s == target ? red : green), want, s.localizedName))
    }
    var replaced = 0
    for t in tiles {
        for name in [NSWindow.didChangeScreenNotification, NSWindow.didMoveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: t.panel, queue: .main) { _ in
                let now = toCG(t.panel.frame)
                log("  +\(ms(t0)) ms \(name.rawValue.replacingOccurrences(of: "NSWindowDid", with: "")) tile for \(t.name): now \(short(now)) on \(t.panel.screen?.localizedName ?? "nil")")
                if now != t.want, replaced < 6 {
                    replaced += 1
                    t.panel.setFrame(toAppKit(t.want), display: true)
                    log("  +\(ms(t0)) ms re-placed tile for \(t.name)")
                }
            }
        }
    }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
        log("  +\(ms(t0)) ms activeSpaceDidChange")
    }
    func report(_ label: String) {
        for t in tiles {
            let now = toCG(t.panel.frame)
            log("\(label): tile for \(t.name) \(now == t.want ? "in place" : "MOVED to \(short(now))") on \(t.panel.screen?.localizedName ?? "nil")")
        }
    }
    let w = NSWindow(contentRect: NSRect(x: target.frame.minX + 200, y: target.frame.minY + 200, width: 500, height: 300), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
    w.title = "lab"
    w.isReleasedWhenClosed = false
    w.backgroundColor = .black
    w.collectionBehavior = [.fullScreenPrimary]
    keep.append(w)
    report("before")
    w.makeKeyAndOrderFront(nil)
    w.setFrameOrigin(NSPoint(x: target.frame.minX + 200, y: target.frame.minY + 200))
    application.activate(ignoringOtherApps: true)
    after(1) { t0 = Date(); log("enter full screen on \(target.localizedName)"); w.toggleFullScreen(nil) }
    after(4.5) { report("in full screen"); shotBars("relocate\(index)-in") }
    after(5) { t0 = Date(); log("leave full screen"); w.toggleFullScreen(nil) }
    after(8.5) {
        report("after leaving")
        shotBars("relocate\(index)-out")
        w.close()
        previous?.activate()
        exit(0)
    }

case "cost":
    var times: [Double] = []
    var asked = 0
    var count = 0
    for _ in 0..<15 {
        let t = Date()
        let r = scanItems()
        times.append(Date().timeIntervalSince(t) * 1000)
        asked = r.appsAsked
        count = r.items.count
    }
    times.sort()
    log("full scan (\(asked) apps asked, \(count) items): min \(Int(times.first!)) ms, median \(Int(times[times.count / 2])) ms, max \(Int(times.last!)) ms")
    let known = scanItems().items
    var refresh: [Double] = []
    for _ in 0..<15 {
        let t = Date()
        _ = known.map { axFrame($0.element) }
        refresh.append(Date().timeIntervalSince(t) * 1000)
    }
    refresh.sort()
    log("refresh of known item frames (\(known.count) items): median \(String(format: "%.1f", refresh[refresh.count / 2])) ms, max \(String(format: "%.1f", refresh.last!)) ms")
    Task {
        do {
            var t = Date()
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            log("SCShareableContent: \(ms(t)) ms")
            guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { exit(1) }
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let bar = barRect(NSScreen.screens[0])
            for (label, rect) in [("whole bar", bar), ("one item", known.last?.frame ?? bar)] {
                let config = SCStreamConfiguration()
                config.sourceRect = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
                config.width = Int(rect.width * 2)
                config.height = Int(rect.height * 2)
                config.showsCursor = false
                var each: [Int] = []
                for _ in 0..<8 {
                    t = Date()
                    _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    each.append(ms(t))
                }
                log("capture \(label) \(config.width)x\(config.height): \(each) ms")
            }
            final class Sink: NSObject, SCStreamOutput {
                var frames = 0
                var complete = 0
                func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
                    guard type == .screen else { return }
                    frames += 1
                    if let attachments = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                       let raw = attachments.first?[.status] as? Int, raw == SCFrameStatus.complete.rawValue { complete += 1 }
                }
            }
            let config = SCStreamConfiguration()
            config.sourceRect = bar
            config.width = Int(bar.width * 2)
            config.height = Int(bar.height * 2)
            config.minimumFrameInterval = CMTime(value: 1, timescale: 10)
            config.showsCursor = false
            let sink = Sink()
            let stream = SCStream(filter: filter, configuration: config, delegate: nil)
            try stream.addStreamOutput(sink, type: .screen, sampleHandlerQueue: .main)
            func cpu() -> Double {
                var u = rusage()
                getrusage(RUSAGE_SELF, &u)
                return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
            }
            let c0 = cpu()
            try await stream.startCapture()
            try await Task.sleep(nanoseconds: 6_000_000_000)
            try await stream.stopCapture()
            let used = cpu() - c0
            log("stream of the whole bar at up to 10 fps for 6 s: \(sink.frames) frames (\(sink.complete) with new content), CPU \(String(format: "%.2f", used)) s = \(String(format: "%.1f", used / 6 * 100))% of a core")
        } catch { log("capture error: \(error)") }
        exit(0)
    }

case "capture":
    // Passive: captures only. What each way of capturing a bar shows on the bar itself (the
    // recording dot, the purple sharing item), what it costs, and whether the bar's own
    // window can be captured without the wallpaper. Pictures go to the folder given.
    let folder = CommandLine.arguments.dropFirst(2).first
    struct Signs: Equatable, CustomStringConvertible {
        var dots: [String]
        var items: [String]
        var description: String { "dots \(dots.isEmpty ? "none" : dots.joined(separator: ", ")); items \(items.count)" }
    }
    func signs() -> Signs {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        var dots: [String] = []
        for w in list {
            let name = w[kCGWindowName as String] as? String ?? ""
            let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            guard name.contains("StatusIndicator") || (b.width <= 40 && b.height <= 40 && (w[kCGWindowLayer as String] as? Int ?? 0) > 1000) else { continue }
            dots.append("\(name) \(short(b)) alpha \(w[kCGWindowAlpha as String] as? Double ?? -1)")
        }
        return Signs(dots: dots.sorted(), items: scanItems().items.map { "\($0.app)/\($0.ident)" }.sorted())
    }
    let base = signs()
    log("before: \(base)")
    @Sendable func watchSigns(_ label: String, _ seconds: Double) async {
        let start = Date()
        var last = base
        while Date().timeIntervalSince(start) < seconds {
            let now = signs()
            if now != last {
                let added = now.items.filter { !last.items.contains($0) }
                let gone = last.items.filter { !now.items.contains($0) }
                log("  \(label) +\(ms(start)) ms: \(now.dots == last.dots ? "" : "dots \(now.dots) ")\(added.isEmpty ? "" : "new \(added) ")\(gone.isEmpty ? "" : "gone \(gone)")")
                last = now
            }
            try? await Task.sleep(for: .milliseconds(40))
        }
        if last == base { log("  \(label): same as before at the end") }
    }
    /// Shares of fully clear and fully solid pixels.
    func alpha(_ image: CGImage) -> String {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CGContext(data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let all = Double(image.width * image.height)
        let clear = Double(stride(from: 3, to: bytes.count, by: 4).filter { bytes[$0] == 0 }.count)
        let solid = Double(stride(from: 3, to: bytes.count, by: 4).filter { bytes[$0] == 255 }.count)
        return "\(Int(clear / all * 100))% clear, \(Int(solid / all * 100))% solid"
    }
    func save(_ image: CGImage, _ name: String) {
        guard let folder else { return }
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
    }
    final class Frames: NSObject, SCStreamOutput {
        var complete = 0
        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen,
                  let all = CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let raw = all.first?[.status] as? Int, raw == SCFrameStatus.complete.rawValue else { return }
            complete += 1
        }
    }
    func cpuTime() -> Double {
        var u = rusage()
        getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }
    Task {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { exit(1) }
            let bar = barRect(NSScreen.screens[0])
            let scale = CGFloat(NSScreen.screens[0].backingScaleFactor)
            let screen = SCContentFilter(display: display, excludingWindows: [])
            let barWindow = content.windows.first { $0.title == "Menubar" && $0.windowLayer == 24 && abs($0.frame.minX - bar.minX) < 1 && abs($0.frame.minY - bar.minY) < 1 }
            log("bar window \(barWindow.map { "id \($0.windowID) \(short($0.frame))" } ?? "not found")")
            func config(_ rect: CGRect?) -> SCStreamConfiguration {
                let c = SCStreamConfiguration()
                if let rect { c.sourceRect = rect }
                c.width = Int(bar.width * scale)
                c.height = Int(bar.height * scale)
                c.showsCursor = false
                c.ignoreShadowsSingleWindow = true
                c.minimumFrameInterval = CMTime(value: 1, timescale: 10)
                return c
            }
            var ways: [(String, SCContentFilter, SCStreamConfiguration)] = [("display", screen, config(CGRect(origin: .zero, size: bar.size)))]
            if let barWindow { ways.append(("bar window", SCContentFilter(desktopIndependentWindow: barWindow), config(nil))) }
            for (name, filter, configuration) in ways {
                var t = Date()
                let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                log("\(name): one picture \(image.width)x\(image.height) in \(ms(t)) ms, \(alpha(image))")
                save(image, name.replacingOccurrences(of: " ", with: "-"))
                await watchSigns("\(name), after one picture", 3)
                async let watching: Void = watchSigns("\(name), a picture a second", 8)
                var each: [Int] = []
                let spent = cpuTime()
                for _ in 0..<6 {
                    t = Date()
                    _ = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
                    each.append(ms(t))
                    try await Task.sleep(for: .seconds(1))
                }
                log("  \(name): \(each) ms each")
                await watching
                _ = spent
                let frames = Frames()
                let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
                try stream.addStreamOutput(frames, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
                try await stream.startCapture()
                await watchSigns("\(name), stream", 6)
                try await stream.stopCapture()
                log("  \(name): stream gave \(frames.complete) frames in 6 s")
                await watchSigns("\(name), after the stream", 3)
            }
        } catch { log("failed: \(error)") }
        exit(0)
    }
    RunLoop.main.run()
case "changes":
    // Passive: streams the main bar's own window and counts how often each item's pixels
    // change by themselves. No names: items are numbered from the left.
    final class Counter: NSObject, SCStreamOutput {
        var spans: [(Int, Int)] = []
        var last: [Int: UInt64] = [:]
        var changes: [Int: [Int]] = [:]
        var frames = 0
        let start = Date()
        func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, let pixels = buffer.imageBuffer else { return }
            frames += 1
            CVPixelBufferLockBaseAddress(pixels, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
            let row = CVPixelBufferGetBytesPerRow(pixels), height = CVPixelBufferGetHeight(pixels)
            guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return }
            for (index, span) in spans.enumerated() {
                var hash: UInt64 = 14_695_981_039_346_656_037
                for y in 0..<height { for x in (span.0 * 4)..<(span.1 * 4) { hash = (hash ^ UInt64(base[y * row + x])) &* 1_099_511_628_211 } }
                if let old = last[index], old != hash { changes[index, default: []].append(Int(Date().timeIntervalSince(start))) }
                last[index] = hash
            }
        }
    }
    let seconds = Double(CommandLine.arguments.dropFirst(2).first ?? "60") ?? 60
    Task {
        do {
            let bar = barRect(NSScreen.screens[0])
            let scale = NSScreen.screens[0].backingScaleFactor
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: { $0.title == "Menubar" && $0.windowLayer == 24 && abs($0.frame.minX - bar.minX) < 1 && abs($0.frame.minY - bar.minY) < 1 }) else { exit(1) }
            let items = scanItems().items.filter { bar.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            let counter = Counter()
            counter.spans = items.map { (Int(max($0.frame.minX - bar.minX, 0) * scale), Int(min($0.frame.maxX - bar.minX, bar.width) * scale)) }
            let config = SCStreamConfiguration()
            config.width = Int(bar.width * scale)
            config.height = Int(bar.height * scale)
            config.showsCursor = false
            config.pixelFormat = kCVPixelFormatType_32BGRA
            config.minimumFrameInterval = CMTime(value: 1, timescale: 10)
            let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: window), configuration: config, delegate: nil)
            try stream.addStreamOutput(counter, type: .screen, sampleHandlerQueue: DispatchQueue(label: "count"))
            // What Accessibility says about each item, to see whether it tells of a change.
            func words(_ item: BarItem) -> String {
                [item.inner, item.element].compactMap { $0 }.flatMap { element in
                    [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute, kAXHelpAttribute].map { axString(element, $0 as String) ?? "" }
                        + [axFrame(element).map { "\($0.width)" } ?? ""]
                }.joined(separator: "|")
            }
            var said = items.map(words)
            var told: [Int: [Int]] = [:]
            try await stream.startCapture()
            let start = Date()
            while Date().timeIntervalSince(start) < seconds {
                try await Task.sleep(for: .seconds(1))
                for (index, item) in items.enumerated() {
                    let now = words(item)
                    if now != said[index] { told[index, default: []].append(Int(Date().timeIntervalSince(start))) }
                    said[index] = now
                }
            }
            try await stream.stopCapture()
            log("\(counter.frames) frames in \(Int(seconds)) s")
            for (index, item) in items.enumerated() {
                let apple = item.ident.hasPrefix("com.apple.menuextra.") ? " (Apple)" : ""
                let times = counter.changes[index] ?? []
                log("item \(index)\(apple), \(Int(item.frame.width)) pt: pixels changed in \(Set(times).count) of \(Int(seconds)) seconds \(Set(times).sorted().prefix(12)); Accessibility changed at \(told[index]?.prefix(12).map { $0 } ?? [])")
            }
        } catch { log("failed: \(error)") }
        exit(0)
    }
    RunLoop.main.run()
case "notch":
    guard let builtIn = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
          let left = builtIn.auxiliaryTopLeftArea, let right = builtIn.auxiliaryTopRightArea else { log("no notched display"); exit(1) }
    let bar = barRect(builtIn)
    let notchCG = CGRect(x: left.maxX, y: bar.minY, width: right.minX - left.maxX, height: bar.height)
    log("notch \(short(notchCG)) w \(Int(notchCG.width))")
    let across = tile(notchCG.insetBy(dx: -40, dy: 0), red)
    let below = tile(CGRect(x: notchCG.minX - 100, y: bar.maxY + 4, width: notchCG.width + 200, height: 30), green)
    after(0.6) {
        log("tile across the notch asked \(short(notchCG.insetBy(dx: -40, dy: 0))), got \(short(toCG(across.frame))) on \(across.screen?.localizedName ?? "nil")")
        log("tile below the bar got \(short(toCG(below.frame)))")
        shot("notch", CGRect(x: notchCG.minX - 140, y: bar.minY, width: notchCG.width + 280, height: bar.height + 40))
        exit(0)
    }

case "mission":
    var made: [String] = []
    for s in NSScreen.screens {
        let bar = barRect(s)
        _ = tile(CGRect(x: bar.maxX - 420, y: bar.minY, width: 60, height: bar.height), red)
        _ = tile(CGRect(x: bar.maxX - 360, y: bar.minY, width: 60, height: bar.height), green, level: 24)
        made.append(s.localizedName)
    }
    log("cover (red, 26) and backdrop (green, 24) on \(made)")
    func toggleMissionControl() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-b", "com.apple.exposelauncher"]
        try? p.run()
        p.waitUntilExit()
    }
    var baseline: [Int: WindowInfo] = [:]
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in log("  activeSpaceDidChange") }
    after(0.4) { baseline = windowList() }
    after(0.5) { log("open Mission Control"); toggleMissionControl() }
    after(1.8) {
        let now = windowList()
        for (id, w) in now.sorted(by: { $0.key < $1.key }) where baseline[id] == nil { log("  NEW in Mission Control: \(w)") }
        let gone = baseline.filter { now[$0.key] == nil }.map { "\($0.value.owner) layer \($0.value.layer) \($0.value.name)" }
        log("  gone in Mission Control: \(gone)")
        log("  front: \(frontName())")
    }
    after(2.0) {
        for (i, s) in NSScreen.screens.enumerated() {
            var r = barRect(s)
            r.size.height = 200
            shot("mission-screen\(i)", r)
        }
        log("captured; close Mission Control")
        toggleMissionControl()
    }
    after(3.5) { shotBars("mission-after"); log("done"); exit(0) }

case "menutarget":
    // lab menutarget: a plain app with menus of its own, so E12 can open menus, move through
    // them with the keyboard and choose entries without touching a real app. Every entry
    // prints "ACTION <title>". Quits by itself after 3 minutes.
    final class Target: NSObject {
        @objc func act(_ sender: NSMenuItem) { print("ACTION \(sender.title)") }
    }
    let target = Target()
    keep.append(target)
    func menu(_ title: String, _ entries: [(String, String, NSEvent.ModifierFlags)]) -> NSMenuItem {
        let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        for (name, key, modifiers) in entries {
            let item = NSMenuItem(title: name, action: #selector(Target.act(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            sub.addItem(item)
        }
        top.submenu = sub
        return top
    }
    let mainMenu = NSMenu()
    mainMenu.addItem(menu("lab", [("About lab target", "", [])]))
    mainMenu.addItem(menu("File", [("Ping A", "k", [.command, .shift]), ("Ping B", "", []), ("Ping C", "", [])]))
    mainMenu.addItem(menu("Edit", [("Edit One", "", []), ("Edit Two", "", [])]))
    mainMenu.addItem(menu("View", [("View One", "", [])]))
    let helpItem = menu("Help", [("lab target Help", "", [])])
    mainMenu.addItem(helpItem)
    application.mainMenu = mainMenu
    application.helpMenu = helpItem.submenu
    application.setActivationPolicy(.regular)
    let screen = NSScreen.screens[0]
    let window = NSWindow(contentRect: NSRect(x: screen.frame.maxX - 420, y: screen.frame.minY + 80, width: 360, height: 100),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.title = "lab menu target (E12)"
    window.isReleasedWhenClosed = false
    window.makeKeyAndOrderFront(nil)
    keep.append(window)
    application.activate(ignoringOtherApps: true)
    after(0.3) { print("READY \(getpid())") }
    after(180) { exit(0) }

case "appmenus":
    // lab appmenus: E12. This process is background-only and covers the app menus with a
    // tile, as the "⋯" button would, while our own test app (lab menutarget) is in front.
    // It reads the menu tree, opens menus by press, moves through them with arrow keys,
    // chooses entries, tries ways to close a menu, types into the Help search field, sends
    // a shortcut under the cover, and opens a menu of our own that mirrors the tree. Keys
    // are posted only while the test app is in front. Escape is never posted.
    application.setActivationPolicy(.prohibited)
    let previous = NSWorkspace.shared.frontmostApplication
    let homePointer = pointer()
    // lab appmenus [STEP]: start at STEP (reading and the cover always run)
    // lab appmenus STEP only: run just that step
    let fromStep = Int(CommandLine.arguments.dropFirst(2).first ?? "") ?? 1
    let onlyStep = CommandLine.arguments.dropFirst(3).first == "only"
    func runs(_ step: Int) -> Bool { onlyStep ? step == fromStep : step >= fromStep }
    // Read from the experiment's thread while our own menu holds the main thread.
    final class Actions { let lock = NSLock(); var list: [String] = [] }
    let actions = Actions()
    let child = Process()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = ["menutarget"]
    let pipe = Pipe()
    child.standardOutput = pipe
    pipe.fileHandleForReading.readabilityHandler = { handle in
        let text = String(data: handle.availableData, encoding: .utf8) ?? ""
        for line in text.split(separator: "\n").map(String.init) {
            if line.hasPrefix("ACTION ") { actions.lock.lock(); actions.list.append(String(line.dropFirst(7))); actions.lock.unlock() }
            log("  [test app] \(line)")
        }
    }
    do { try child.run() } catch { log("could not start the test app: \(error)"); exit(1) }
    let tpid = child.processIdentifier

    func onMain<T>(_ body: () -> T) -> T { DispatchQueue.main.sync(execute: body) }
    func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }
    // Not through the main thread: our own menu holds it while it is open (step 9).
    func frontPid() -> pid_t { NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0 }
    func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
        precondition(code != 53, "never post Escape")
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
            usleep(30000)
        }
    }
    /// Letters as real key presses (US layout), for fields that ignore text-only events.
    func typeKeys(_ text: String) {
        let codes: [Character: CGKeyCode] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
            "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32, "i": 34, "p": 35,
            "l": 37, "j": 38, "k": 40, "n": 45, "m": 46]
        for ch in text {
            guard let code = codes[Character(ch.lowercased())] else { continue }
            key(code, ch.isUppercase ? [.maskShift] : [])
        }
    }
    func type(_ text: String) {
        let source = CGEventSource(stateID: .hidSystemState)
        for ch in text.utf16 {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                var unit = ch
                event?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &unit)
                event?.post(tap: .cghidEventTap)
                usleep(30000)
            }
        }
    }
    func click(_ p: CGPoint) {
        mouse(.mouseMoved, p)
        usleep(60000)
        mouse(.leftMouseDown, p)
        usleep(50000)
        mouse(.leftMouseUp, p)
        usleep(60000)
    }
    /// Keys go to the front app; post them only while that is our test app.
    func safeToType(_ what: String) -> Bool {
        let ok = frontPid() == tpid
        if !ok { log("  SKIP \(what): the test app is not in front") }
        return ok
    }
    /// On-screen menu windows (layer 101) of one process, or of every process.
    func menuWindows(pid: pid_t? = nil) -> [(owner: String, frame: CGRect)] {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        return list.compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 101 else { return nil }
            if let pid, w[kCGWindowOwnerPID as String] as? pid_t != pid { return nil }
            let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            return (w[kCGWindowOwnerName as String] as? String ?? "?", b)
        }
    }
    func waitMenus(open: Bool, pid: pid_t, within seconds: Double) -> (ok: Bool, ms: Int, frames: [CGRect]) {
        let t0 = Date()
        while Date().timeIntervalSince(t0) < seconds {
            let frames = menuWindows(pid: pid).map(\.frame)
            if frames.isEmpty != open { return (true, ms(t0), frames) }
            pause(0.02)
        }
        return (false, ms(t0), menuWindows(pid: pid).map(\.frame))
    }
    func waitAction(_ title: String, within seconds: Double) -> Bool {
        let t0 = Date()
        while Date().timeIntervalSince(t0) < seconds {
            actions.lock.lock()
            let seen = actions.list.contains(title)
            actions.lock.unlock()
            if seen { return true }
            pause(0.05)
        }
        return false
    }
    /// A press from its own queue: a press on a menu title may not return until the menu
    /// closes, so it gets a short timeout and the experiment goes on without waiting.
    func press(_ element: AXUIElement, _ label: String) {
        let t0 = Date()
        DispatchQueue.global().async {
            AXUIElementSetMessagingTimeout(element, 0.3)
            let r = AXUIElementPerformAction(element, kAXPressAction as CFString)
            log("  press \(label) returned \(r.rawValue) after \(ms(t0)) ms")
        }
    }
    func number(_ element: AXUIElement, _ attribute: String) -> Int? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return (value as? NSNumber)?.intValue
    }
    final class Node {
        let element: AXUIElement
        let role: String
        let title: String
        let shortcut: String
        var children: [Node] = []
        init(_ element: AXUIElement, depth: Int, limit: Int) {
            self.element = element
            role = axString(element, kAXRoleAttribute as String) ?? "?"
            title = axString(element, kAXTitleAttribute as String) ?? ""
            shortcut = axString(element, "AXMenuItemCmdChar") ?? ""
            if depth < limit { children = axChildren(element).map { Node($0, depth: depth + 1, limit: limit) } }
        }
        var count: Int { 1 + children.map(\.count).reduce(0, +) }
        /// The entries of a menu title: title → AXMenu → items.
        var entries: [Node] { children.first { $0.role == "AXMenu" }?.children ?? [] }
        func find(_ test: (Node) -> Bool) -> Node? {
            if test(self) { return self }
            for c in children { if let hit = c.find(test) { return hit } }
            return nil
        }
    }
    func menuTree(pid: pid_t, limit: Int = 8) -> (root: Node?, ms: Int) {
        let t0 = Date()
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        guard let bar = axElement(app, kAXMenuBarAttribute as String) else { return (nil, ms(t0)) }
        let root = Node(bar, depth: 0, limit: limit)
        return (root, ms(t0))
    }

    final class Catcher: NSView {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) { log("  our cover got mouseDown") }
    }
    final class Mirror: NSObject {
        @objc func choose(_ sender: NSMenuItem) {
            guard let element = sender.representedObject as AnyObject? else { return }
            log("  our menu chose \"\(sender.title)\"; pressing the real entry")
            let target = element as! AXUIElement
            DispatchQueue.global().async {
                AXUIElementSetMessagingTimeout(target, 0.5)
                let r = AXUIElementPerformAction(target, kAXPressAction as CFString)
                log("  press of the real entry returned \(r.rawValue)")
            }
        }
    }
    let mirror = Mirror()
    keep.append(mirror)

    func finish(_ cover: Tile?) {
        onMain {
            cover?.orderOut(nil)
            child.terminate()
            previous?.activate()
            CGWarpMouseCursorPosition(homePointer)
        }
        pause(0.6)
        log("done; front \(onMain { frontName() })")
        exit(0)
    }

    Thread.detachNewThread {
        // 0. The test app in front.
        var waited = 0.0
        while frontPid() != tpid, waited < 5 { pause(0.1); waited += 0.1 }
        guard frontPid() == tpid else { log("the test app never came to the front; stopping"); finish(nil); return }
        pause(0.4)
        log("test app pid \(tpid) in front after \(Int(waited * 1000)) ms")

        // 1. Reading the tree.
        let read = menuTree(pid: tpid)
        guard let root = read.root else { log("no menu bar for the test app"); finish(nil); return }
        let titles = root.children
        log("1. test app: \(titles.count) menu titles, \(root.count) elements, read in \(read.ms) ms")
        for t in titles {
            let entries = t.entries.map { $0.title + ($0.shortcut.isEmpty ? "" : " [\($0.shortcut) mods \(number($0.element, "AXMenuItemCmdModifiers") ?? -1)]") }
            log("   \"\(t.title)\" \(axFrame(t.element).map(short) ?? "?") → \(entries)")
        }
        if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
            let r = menuTree(pid: finder.processIdentifier)
            log("   Finder (not in front): \(r.root?.children.count ?? 0) titles, \(r.root?.count ?? 0) elements, \(r.ms) ms")
        }
        if let previous, previous.processIdentifier != tpid {
            let r = menuTree(pid: previous.processIdentifier)
            log("   the app in front before the test: \(r.root?.children.count ?? 0) titles, \(r.root?.count ?? 0) elements, \(r.ms) ms")
        }

        // 2. The cover, as the "⋯" button: over every title but the Apple menu.
        let frames = titles.dropFirst().compactMap { axFrame($0.element) }
        guard let first = frames.first, let last = frames.last else { finish(nil); return }
        let coverRect = CGRect(x: first.minX, y: first.minY, width: last.maxX - first.minX, height: first.height)
        let cover: Tile = onMain {
            let t = tile(coverRect, NSColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1), clickThrough: false)
            t.contentView = Catcher(frame: t.contentView?.bounds ?? .zero)
            return t
        }
        let coverPoint = CGPoint(x: coverRect.midX, y: coverRect.midY)
        log("2. cover over the menus \(short(coverRect))")
        pause(0.4)

        func title(_ name: String) -> Node? { titles.first { $0.title == name } }
        guard let file = title("File"), let edit = title("Edit"), let help = title("Help") else { finish(cover); return }

        var w: (ok: Bool, ms: Int, frames: [CGRect]) = (false, 0, [])
        // 3. Open a menu by press, under the cover.
        if runs(3) {
            press(file.element, "File")
            w = waitMenus(open: true, pid: tpid, within: 2)
            log("3. File menu \(w.ok ? "opened after \(w.ms) ms at \(w.frames.map(short))" : "did not open"); File title at \(axFrame(file.element).map(short) ?? "?")")
            shot("e12-file-open", CGRect(x: coverRect.minX - 60, y: 0, width: 700, height: 220))
        }

        // 4. Keyboard: Right to the next menu, Down, Return.
        if runs(4), w.ok, safeToType("arrow keys") {
            key(124)
            pause(0.4)
            let moved = menuWindows(pid: tpid).map(\.frame)
            log("4. after Right: menus at \(moved.map(short)); Edit title at \(axFrame(edit.element).map(short) ?? "?")")
            key(125)
            pause(0.2)
            if safeToType("Return") { key(36) }
            log("   Down, Return: chose \"Edit One\": \(waitAction("Edit One", within: 1.5))")
            w = waitMenus(open: false, pid: tpid, within: 1)
            log("   menus closed after choosing: \(w.ok)")
        }

        // 5. Ways to close an open menu.
        func closeWith(_ label: String, _ act: () -> Void) {
            press(file.element, "File")
            guard waitMenus(open: true, pid: tpid, within: 2).ok else { log("5. \(label): File did not open"); return }
            pause(0.3)
            act()
            let r = waitMenus(open: false, pid: tpid, within: 1.2)
            log("5. close by \(label): \(r.ok ? "closed after \(r.ms) ms" : "still open")")
            if !r.ok {
                click(coverPoint)
                log("   cleaned up with a click on our cover: closed \(waitMenus(open: false, pid: tpid, within: 1.2).ok)")
            }
            pause(0.3)
        }
        if runs(5) {
            closeWith("AXCancel on the title") {
                AXUIElementSetMessagingTimeout(file.element, 0.3)
                log("   AXCancel returned \(AXUIElementPerformAction(file.element, kAXCancelAction as CFString).rawValue)")
            }
            closeWith("a second press on the title") { press(file.element, "File again") }
            closeWith("a click on our cover") { click(coverPoint) }
        }

        // 6. Press an entry without opening its menu.
        if runs(6), let pingB = file.entries.first(where: { $0.title == "Ping B" }) {
            press(pingB.element, "File › Ping B")
            var flashed = false
            let t0 = Date()
            while Date().timeIntervalSince(t0) < 1.0 {
                if !menuWindows(pid: tpid).isEmpty { flashed = true }
                pause(0.02)
            }
            log("6. press on a closed entry chose \"Ping B\": \(waitAction("Ping B", within: 0.5)); a menu showed meanwhile: \(flashed)")
        }

        // 7. A shortcut while the cover is up.
        if runs(7), safeToType("the shortcut") {
            key(40, [.maskCommand, .maskShift])
            log("7. shortcut ⇧⌘K under the cover chose \"Ping A\": \(waitAction("Ping A", within: 1.5))")
            pause(0.3)
            log("   menus open after the shortcut: \(menuWindows(pid: tpid).map { short($0.frame) })")
            pause(1.0)
        }

        // 8. The Help menu's search field.
        let leftArea = CGRect(x: 0, y: 0, width: 760, height: 360)
        if runs(8) {
            log("8. before: menus open \(menuWindows(pid: tpid).map { short($0.frame) }); Help title at \(axFrame(help.element).map(short) ?? "?")")
            press(help.element, "Help")
            w = waitMenus(open: true, pid: tpid, within: 2)
            log("   Help menu \(w.ok ? "opened after \(w.ms) ms at \(w.frames.map(short))" : "did not open")")
            pause(0.4)
            shot("e12-help-open", leftArea)
            if w.ok {
                let live = Node(help.element, depth: 0, limit: 5)
                let field = live.find { $0.role.contains("Field") }
                let focused = field.flatMap { number($0.element, kAXFocusedAttribute as String) }
                log("   search field: \(field.map { "\($0.role) \"\(axString($0.element, kAXValueAttribute as String) ?? "")\" focused \(focused ?? -1)" } ?? "none"); entries \(live.entries.map { "\($0.role):\($0.title)" })")
                if safeToType("text into Help search") {
                    type("Ping")
                    pause(1.2)
                    let after = Node(help.element, depth: 0, limit: 6)
                    let value = after.find { $0.role.contains("Field") }.flatMap { axString($0.element, kAXValueAttribute as String) }
                    log("   typed \"Ping\": field holds \"\(value ?? "?")\"; entries now \(after.entries.map(\.title)); menu windows \(menuWindows().map { "\($0.owner) \(short($0.frame))" })")
                    shot("e12-help-typed", leftArea)
                    if (value ?? "").isEmpty, safeToType("key presses into Help search") {
                        typeKeys("Ping")
                        pause(1.2)
                        let again = Node(help.element, depth: 0, limit: 6)
                        let held = again.find { $0.role.contains("Field") }.flatMap { axString($0.element, kAXValueAttribute as String) }
                        log("   pressed P-i-n-g as keys: field holds \"\(held ?? "?")\"")
                        shot("e12-help-keys", leftArea)
                    }
                }
                if let field, (axString(field.element, kAXValueAttribute as String) ?? "").isEmpty {
                    let r = AXUIElementSetAttributeValue(field.element, kAXValueAttribute as CFString, "Ping" as CFString)
                    pause(1.2)
                    let after = Node(help.element, depth: 0, limit: 6)
                    log("   set the field's value through Accessibility: \(r.rawValue); holds \"\(axString(field.element, kAXValueAttribute as String) ?? "?")\"; entries now \(after.entries.map(\.title))")
                    shot("e12-help-set", leftArea)
                }
                click(coverPoint)
                log("   closed by a click on our cover: \(waitMenus(open: false, pid: tpid, within: 1.5).ok)")
            }
            pause(0.4)
        }

        // 9. A menu of our own, mirroring the tree, popped up from the cover. While it is
        // open, AppKit tracks it on the main thread, which then runs nothing else we queue
        // (the first run of this step hung waiting for it), so this thread checks the window
        // list and our action log directly, and closes the menu through the run loop.
        let mirrorTitles = titles.dropFirst()
        final class Holder { var menu: NSMenu? }
        let holder = Holder()
        func cancelOurMenu() {
            guard let menu = holder.menu else { return }
            CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) { menu.cancelTracking() }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        }
        if runs(9) {
        onMain {
            let menu = NSMenu(title: "mirror")
            holder.menu = menu
            for t in mirrorTitles {
                let top = NSMenuItem(title: t.title, action: nil, keyEquivalent: "")
                let sub = NSMenu(title: t.title)
                for e in t.entries {
                    let item = NSMenuItem(title: e.title, action: #selector(Mirror.choose(_:)), keyEquivalent: "")
                    item.target = mirror
                    item.representedObject = e.element
                    sub.addItem(item)
                }
                top.submenu = sub
                menu.addItem(top)
            }
            DispatchQueue.main.async {
                guard let view = cover.contentView else { return }
                log("   our menu pops up")
                menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: view)
                log("   our menu closed")
            }
        }
        pause(0.8)
        let ours = menuWindows(pid: getpid())
        log("9. our menu: \(ours.isEmpty ? "not shown" : "shown at \(ours.map { short($0.frame) })"); \(mirrorTitles.count) titles")
        shot("e12-mirror", CGRect(x: coverRect.minX - 20, y: 0, width: 600, height: 260))
        var chose = false
        if !ours.isEmpty, safeToType("keys into our menu") {
            key(125); pause(0.15)
            key(125); pause(0.15)
            key(124); pause(0.3)
            key(125); pause(0.15)
            if safeToType("Return into our menu") { key(36) }
            chose = waitAction("Ping B", within: 1.5)
            log("   keys Down Down Right Down Return chose \"Ping B\": \(chose); our menu still open: \(!menuWindows(pid: getpid()).isEmpty)")
        }
        if !chose, let main = menuWindows(pid: getpid()).first?.frame {
            // The pointer instead: rows are evenly spaced inside the menu's padding.
            let row = (main.height - 10) / CGFloat(mirrorTitles.count)
            let fileRow = CGPoint(x: main.midX, y: main.minY + 5 + row * 1.5)
            mouse(.mouseMoved, fileRow)
            pause(0.5)
            let subs = menuWindows(pid: getpid()).map(\.frame).filter { $0 != main }
            if let sub = subs.first {
                let subRow = (sub.height - 10) / 3
                let target = CGPoint(x: sub.midX, y: sub.minY + 5 + subRow * 1.5)
                mouse(.mouseMoved, CGPoint(x: sub.minX + 10, y: fileRow.y))
                pause(0.1)
                click(target)
                chose = waitAction("Ping B", within: 1.5)
                log("   by pointer: File row, then the second entry, chose \"Ping B\": \(chose)")
            } else {
                log("   by pointer: no submenu appeared")
            }
        }
        if !menuWindows(pid: getpid()).isEmpty {
            click(coverPoint)
            pause(0.4)
            log("   our menu closed by a click on our cover: \(menuWindows(pid: getpid()).isEmpty)")
        }
        if !menuWindows(pid: getpid()).isEmpty {
            cancelOurMenu()
            pause(0.4)
            log("   our menu closed by cancelTracking: \(menuWindows(pid: getpid()).isEmpty)")
        }
        }

        // 10. The Apple menu, pressed from here: whose window opens.
        if runs(10), let apple = titles.first {
            let before = Set(menuWindows().map { "\($0.owner) \(short($0.frame))" })
            press(apple.element, "Apple menu")
            pause(0.8)
            let opened = menuWindows().filter { !before.contains("\($0.owner) \(short($0.frame))") }
            log("10. Apple menu: \(opened.isEmpty ? "nothing opened" : opened.map { "\($0.owner) \(short($0.frame))" }.joined(separator: ", "))")
            if !opened.isEmpty {
                click(coverPoint)
                pause(0.5)
                log("   after a click on our cover, still open: \(menuWindows().filter { !before.contains("\($0.owner) \(short($0.frame))") }.count)")
            }
        }

        // 11. Keyboard access to the bar (Control-F2), with the cover up.
        // Function keys from a real keyboard carry the fn flag, so try without and with it.
        for (label, flags) in [("Control-F2", CGEventFlags.maskControl), ("Control-F2 with fn", [.maskControl, .maskSecondaryFn])]
        where runs(11) && safeToType(label) {
            key(120, flags)
            pause(0.5)
            let selected = Node(root.element, depth: 0, limit: 1).children.filter { number($0.element, kAXSelectedAttribute as String) == 1 }.map(\.title)
            if safeToType("Down after \(label)") { key(125) }
            pause(0.6)
            let open = menuWindows(pid: tpid)
            log("11. \(label): selected titles \(selected); then Down: menus open \(open.map { short($0.frame) })")
            if !open.isEmpty { shot("e12-ctrl-f2", leftArea) }
            click(coverPoint)
            pause(0.5)
            log("   after a click on our cover: menus open \(menuWindows(pid: tpid).count)")
        }

        log("12. the cover beside expanded overflow needs the notched display: \(NSScreen.screens.contains { $0.safeAreaInsets.top > 0 } ? "present, not run in this mode" : "not connected, not run")")
        finish(cover)
    }

case "music":
    // lab music DIR [VIDEO | look]: one YouTube Music page that plays and is browsed, from a
    // background-only process; silent and signed out, in a panel at the bottom left.
    application.setActivationPolicy(.prohibited)
    let folder = URL(fileURLWithPath: CommandLine.arguments.dropFirst(2).first ?? ".")
    let video = CommandLine.arguments.dropFirst(3).first ?? "dQw4w9WgXcQ"
    Task { @MainActor in
        musicLab = MusicLab(folder: folder)
        if video == "look" { await musicLab?.look() } else { await musicLab?.run(video: video) }
    }

default:
    print("usage: lab displays | clicktile [key|prohibited] | menus NAME | menucover NAME | relocate N | cost | slowapps | notch | mission | autohide | autohidetiming | statusitem SECONDS | overflow | appmenus | music DIR")
    exit(2)
}

application.run()
