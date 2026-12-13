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
//   lab notch       tiles across the notch and just below the bar
//   lab mission     tiles while Mission Control is open
//   lab slowapps    which apps answer the extras-bar question slowly
//   lab autohide, lab autohidetiming   with the bar set to hide automatically: tiles,
//                   signals, and the bar window's slide frame by frame
//   lab statusitem SECONDS   hold a status item (run from a test app bundle)
//   lab overflow    expand and collapse the system overflow on the notched display
//
// Every mode removes what it made and puts the pointer and focus back.

import AppKit
import ApplicationServices
import FluidAX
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
let shots = "/private/tmp/claude-501/s/807388386991/scratchpad/shots"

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
    item.button?.title = "◆fluid"
    keep.append(item)
    log("status item made; holding \(Int(seconds)) s")
    Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in
        let frame = item.button?.window?.frame ?? .zero
        log("  isVisible \(item.isVisible), window visible \(item.button?.window?.isVisible ?? false), frame \(short(toCG(frame)))")
    }
    after(seconds) { NSStatusBar.system.removeStatusItem(item); log("removed"); exit(0) }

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

default:
    print("usage: lab displays | clicktile [key|prohibited] | menus NAME | menucover NAME | relocate N | cost | slowapps | notch | mission | autohide | autohidetiming | statusitem SECONDS | overflow")
    exit(2)
}

application.run()
