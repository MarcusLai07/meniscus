// probe: small, reversible experiments on the live bar. Each says what it does.
//
//   probe item    add a status item of our own, widen it, then remove it
//   probe cover   draw a coloured pill over the Clock for 4 s, then remove it
//   probe press   press the Clock through Accessibility, look for Notification
//                 Center, then press it again to close it
//
// Everything is undone before the tool exits.

import AppKit
import ApplicationServices
import FluidAX

setbuf(stdout, nil)
let clock: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    return f
}()
func stamp() -> String { clock.string(from: Date()) }
func log(_ text: String) { print("\(stamp())  \(text)") }

func after(_ seconds: Double, _ body: @escaping () -> Void) {
    DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: body)
}

func clockElement() -> (host: AXUIElement, frame: CGRect)? {
    for app in NSWorkspace.shared.runningApplications where app.bundleIdentifier == "com.apple.MenuBarAgent" {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let extras = axElement(element, "AXExtrasMenuBar") else { continue }
        for child in axChildren(extras) {
            if let inner = axChildren(child).first,
               axString(inner, kAXIdentifierAttribute as String) == "com.apple.menuextra.clock",
               let frame = axFrame(child) {
                return (inner, frame)
            }
        }
    }
    return nil
}

func windows(ownedBy name: String) -> [String] {
    let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
    return list.compactMap { w in
        guard (w[kCGWindowOwnerName as String] as? String)?.contains(name) == true else { return nil }
        let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
        return "layer \(w[kCGWindowLayer as String] ?? "?") \(Int(b.minX)),\(Int(b.minY)) \(Int(b.width))x\(Int(b.height)) \"\(w[kCGWindowName as String] ?? "")\""
    }
}

let mode = CommandLine.arguments.dropFirst().first ?? ""
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
var keep: [AnyObject] = []

switch mode {
case "item":
    log("creating a status item")
    after(0.5) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "◆"
        keep.append(item)
        log("created: title ◆")
        // probe item hold: keep it for 25 s instead of 6 s
        let hold = CommandLine.arguments.contains("hold")
        after(3) { item.button?.title = "◆ widened 12345"; log("widened") }
        after(hold ? 25 : 6) { NSStatusBar.system.removeStatusItem(item); log("removed") }
        after(hold ? 27 : 8) { log("done"); exit(0) }
    }
case "cover":
    guard let (_, frame) = clockElement() else { log("no Clock found"); exit(1) }
    // Accessibility frames are top-left based; AppKit's are bottom-left.
    let screen = NSScreen.screens[0]
    let rect = NSRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
    let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.backgroundColor = NSColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1)
    panel.isOpaque = true
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    panel.orderFrontRegardless()
    keep.append(panel)
    log("cover shown over \(Int(frame.minX))–\(Int(frame.maxX)); mine: \(windows(ownedBy: "probe"))")
    after(4) { log("cover removed"); panel.orderOut(nil); exit(0) }
case "press":
    guard let (inner, _) = clockElement() else { log("no Clock found"); exit(1) }
    var actions: CFArray?
    AXUIElementCopyActionNames(inner, &actions)
    log("Clock actions: \(actions as? [String] ?? [])")
    log("before: NotificationCenter windows \(windows(ownedBy: "Notification Center"))")
    // probe press [Action]: AXPress by default; AXShowMenu is the other one offered.
    let action = CommandLine.arguments.dropFirst(2).first ?? kAXPressAction as String
    log("performing \(action)")
    let result = AXUIElementPerformAction(inner, action as CFString)
    log("AXPress result: \(result.rawValue)")
    after(2.5) {
        log("after press: NotificationCenter windows \(windows(ownedBy: "Notification Center"))")
        let again = AXUIElementPerformAction(inner, action as CFString)
        log("second AXPress result: \(again.rawValue)")
        after(1.2) {
            log("after second press: NotificationCenter windows \(windows(ownedBy: "Notification Center"))")
            exit(0)
        }
    }
case "click":
    // probe click [cover]: a real mouse click on the Clock, optionally with our
    // own click-through panel drawn over it. Puts the pointer back afterwards.
    guard let (_, frame) = clockElement() else { log("no Clock found"); exit(1) }
    let covered = CommandLine.arguments.contains("cover")
    if covered {
        let screen = NSScreen.screens[0]
        let rect = NSRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.backgroundColor = NSColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1)
        panel.isOpaque = true
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.orderFrontRegardless()
        keep.append(panel)
        log("click-through cover shown")
    }
    let home = CGEvent(source: nil)?.location ?? .zero
    let target = CGPoint(x: frame.midX, y: frame.midY)
    func click(_ point: CGPoint) {
        for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            event?.post(tap: .cghidEventTap)
            usleep(60_000)
        }
    }
    after(0.8) {
        log("before: NotificationCenter windows \(windows(ownedBy: "Notification"))")
        click(target)
        log("clicked at \(Int(target.x)),\(Int(target.y)) covered=\(covered)")
        after(1.5) {
            log("after click: NotificationCenter windows \(windows(ownedBy: "Notification"))")
            after(1.2) {
                click(target)
                after(1.2) {
                    log("after second click: NotificationCenter windows \(windows(ownedBy: "Notification"))")
                    CGWarpMouseCursorPosition(home)
                    log("pointer restored")
                    exit(0)
                }
            }
        }
    }
case "fullscreen":
    // Does the bar go away in a full-screen Space, and does our cover with the
    // same settings as the LeftBar's follow it?
    application.setActivationPolicy(.regular)
    let screen = NSScreen.screens[0]
    let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.title = "probe"
    window.backgroundColor = .black
    window.collectionBehavior = [.fullScreenPrimary]
    let panel = NSPanel(contentRect: NSRect(x: 1332, y: screen.frame.maxY - 33, width: 114, height: 33), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.backgroundColor = NSColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1)
    panel.isOpaque = true
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    // probe fullscreen aux: let the cover follow into full-screen Spaces
    let aux = CommandLine.arguments.contains("aux")
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, aux ? .fullScreenAuxiliary : .fullScreenNone]
    log("cover behaviour: \(aux ? "fullScreenAuxiliary" : "fullScreenNone")")
    if CommandLine.arguments.contains("shield") {
        panel.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        log("cover level: shielding (\(CGShieldingWindowLevel()))")
    }
    panel.orderFrontRegardless()
    keep.append(contentsOf: [window, panel])
    func report(_ label: String) {
        let list = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
        let bars = list.filter { ($0[kCGWindowName as String] as? String) == "Menubar" && ($0[kCGWindowOwnerName as String] as? String) == "Window Server" }
        let boxes = bars.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        let onScreen = bars.map { ($0[kCGWindowIsOnscreen as String] as? Bool) ?? false }
        log("\(label): Window Server 'Menubar' windows \(boxes.map { "y \(Int($0.minY)) h \(Int($0.height))" }) onscreen \(onScreen); visibleFrame top gap \(screen.frame.maxY - screen.visibleFrame.maxY); our cover visible: \(panel.occlusionState.contains(.visible)); full screen: \(window.styleMask.contains(.fullScreen))")
    }
    func shot(_ name: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-R0,0,1470,60", "/private/tmp/claude-501/s/807388386991/scratchpad/shots/\(name).png"]
        try? p.run(); p.waitUntilExit()
    }
    report("before")
    window.makeKeyAndOrderFront(nil)
    application.activate(ignoringOtherApps: true)
    after(1) { window.toggleFullScreen(nil) }
    after(4) { report("in full screen"); shot("fullscreen") }
    after(5) { window.toggleFullScreen(nil) }
    after(8) { report("after leaving"); window.close(); panel.orderOut(nil); exit(0) }
case "clickat":
    // probe clickat X Y: one real click at a screen point, pointer put back.
    let args = CommandLine.arguments.dropFirst(2).compactMap { Double($0) }
    guard args.count == 2 else { print("usage: probe clickat X Y"); exit(2) }
    let home = CGEvent(source: nil)?.location ?? .zero
    let point = CGPoint(x: args[0], y: args[1])
    for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(60_000)
    }
    log("clicked at \(Int(point.x)),\(Int(point.y))")
    after(0.4) { CGWarpMouseCursorPosition(home); log("pointer restored"); exit(0) }
default:
    print("usage: probe item | cover | press | click [cover] | fullscreen [aux] [shield] | clickat X Y")
    exit(2)
}
application.run()
