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
import MeniscusAX
import ScreenCaptureKit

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

final class FreePanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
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

try? FileManager.default.createDirectory(atPath: NSTemporaryDirectory() + "meniscus-shots", withIntermediateDirectories: true)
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
case "capture":
    // probe capture <owner>: with our opaque cover over the item, capture the item's
    // pixels through ScreenCaptureKit excluding our own windows. Saves PNGs.
    let owner = CommandLine.arguments.dropFirst(2).first ?? ""
    var found: CGRect?
    for app in NSWorkspace.shared.runningApplications where (app.localizedName ?? "").contains(owner) {
        if let extras = axElement(AXUIElementCreateApplication(app.processIdentifier), "AXExtrasMenuBar"),
           let child = axChildren(extras).first, let f = axFrame(child) { found = f }
    }
    guard let frame = found else { log("no item"); exit(1) }
    let screen = NSScreen.screens[0]
    let panel = NSPanel(contentRect: NSRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    panel.backgroundColor = NSColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1)
    panel.isOpaque = true
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    panel.orderFrontRegardless()
    keep.append(panel)
    log("cover shown over item \(frame)")
    func save(_ image: CGImage, _ name: String) {
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: NSTemporaryDirectory() + "meniscus-shots/\(name).png"))
        log("saved \(name): \(image.width)x\(image.height)")
    }
    after(0.6) {
        Task {
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { log("no display"); exit(1) }
                let mine = content.windows.filter { $0.owningApplication?.processID == ProcessInfo.processInfo.processIdentifier }
                log("SC windows of ours: \(mine.count); excluding them")
                for (label, exclude) in [("excluding", mine), ("including", [])] {
                    let filter = SCContentFilter(display: display, excludingWindows: exclude)
                    let config = SCStreamConfiguration()
                    config.sourceRect = frame
                    config.width = Int(frame.width * 2); config.height = Int(frame.height * 2)
                    config.showsCursor = false
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    save(image, "e5-\(label)")
                }
            } catch { log("capture error: \(error)") }
            exit(0)
        }
    }
case "pressitem":
    // probe pressitem <owner substring> [cover]: AXPress a third-party item and report
    // which windows appear and where, to learn where its menu anchors. With "cover" our
    // click-through panel sits over the item first.
    let wanted = CommandLine.arguments.dropFirst(2).first ?? ""
    func snapshot() -> [Int: String] {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        var out: [Int: String] = [:]
        for w in list {
            let id = w[kCGWindowNumber as String] as? Int ?? 0
            let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            out[id] = "[\(w[kCGWindowOwnerName as String] ?? "?")] layer \(w[kCGWindowLayer as String] ?? "?") x \(Int(b.minX))–\(Int(b.maxX)) y \(Int(b.minY))–\(Int(b.maxY)) \"\(w[kCGWindowName as String] ?? "")\""
        }
        return out
    }
    var target: (AXUIElement, CGRect, String)?
    for app in NSWorkspace.shared.runningApplications where (app.localizedName ?? "").contains(wanted) {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        guard let extras = axElement(element, "AXExtrasMenuBar") else { continue }
        if let child = axChildren(extras).first, let frame = axFrame(child) { target = (child, frame, app.localizedName ?? "") }
    }
    guard let (item, frame, name) = target else { log("no item for \(wanted)"); exit(1) }
    var actions: CFArray?
    AXUIElementCopyActionNames(item, &actions)
    log("item of \(name): x \(Int(frame.minX))–\(Int(frame.maxX)) y \(Int(frame.minY))–\(Int(frame.maxY)) actions \(actions as? [String] ?? [])")
    if CommandLine.arguments.contains("cover") {
        let screen = NSScreen.screens[0]
        let rect = NSRect(x: frame.minX, y: screen.frame.maxY - frame.maxY, width: frame.width, height: frame.height)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.backgroundColor = NSColor(red: 0.9, green: 0.2, blue: 0.3, alpha: 1)
        panel.isOpaque = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.orderFrontRegardless()
        keep.append(panel)
        log("cover shown")
    }
    let before = snapshot()
    after(0.5) {
        log("AXPress result: \(AXUIElementPerformAction(item, kAXPressAction as CFString).rawValue)")
        after(1.5) {
            for (id, text) in snapshot().sorted(by: { $0.key < $1.key }) where before[id] == nil { log("NEW window \(id) \(text)") }
            log("hold for capture")
            after(2.5) {
                _ = AXUIElementPerformAction(item, kAXPressAction as CFString)
                after(1) { exit(0) }
            }
        }
    }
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
case "fsdetect":
    // probe fsdetect: put our own window into full screen and log every signal that
    // could tell a full-screen Space from a normal one, to find a reliable detector.
    application.setActivationPolicy(.regular)
    let fsWindow = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 600, height: 400), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    fsWindow.title = "probe fs"
    fsWindow.backgroundColor = .black
    fsWindow.collectionBehavior = [.fullScreenPrimary]
    keep.append(fsWindow)
    func signals(_ label: String) {
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
        for (i, screen) in NSScreen.screens.enumerated() {
            let f = screen.frame
            let top = CGRect(x: f.minX, y: 0, width: f.width, height: f.height) // size only
            let cover = list.filter { w in
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                      let b = (w[kCGWindowBounds as String] as? NSDictionary).flatMap({ CGRect(dictionaryRepresentation: $0) }) else { return false }
                return abs(b.width - top.width) < 1 && abs(b.height - top.height) < 1
            }.map { "\($0[kCGWindowOwnerName as String] ?? "?")" }
            let bars = list.filter { ($0[kCGWindowName as String] as? String) == "Menubar" && ($0[kCGWindowOwnerName as String] as? String) == "Window Server" }.count
            log("\(label): screen \(i) \(Int(f.width))x\(Int(f.height)) visibleFrame top gap \(f.maxY - screen.visibleFrame.maxY) | layer-0 windows of exactly screen size: \(cover) | Window Server 'Menubar' windows (all screens): \(bars)")
        }
        let front = NSWorkspace.shared.frontmostApplication
        log("\(label): front \(front?.localizedName ?? "?"); our presentationOptions \(application.presentationOptions.rawValue); our window fullScreen \(fsWindow.styleMask.contains(.fullScreen)); menuBarVisible via NSMenu.menuBarVisible() \(NSMenu.menuBarVisible())")
    }
    NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in log("activeSpaceDidChange") }
    func fsShot(_ name: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-R1800,0,760,60", NSTemporaryDirectory() + "meniscus-shots/\(name).png"]
        try? p.run(); p.waitUntilExit()
    }
    signals("before")
    fsWindow.makeKeyAndOrderFront(nil)
    application.activate(ignoringOtherApps: true)
    after(1) { fsWindow.toggleFullScreen(nil) }
    after(4) { signals("in full screen"); log("our windows: \(windows(ownedBy: "probe"))"); fsShot("fs-in") }
    after(5) { fsWindow.toggleFullScreen(nil) }
    after(8) { signals("after leaving"); fsWindow.close(); exit(0) }
case "fullscreen":
    // Does the bar go away in a full-screen Space, and does our cover with the
    // same settings as the LeftBar's follow it?
    application.setActivationPolicy(.regular)
    let screen = NSScreen.screens[Int(ProcessInfo.processInfo.environment["SCREEN"] ?? "0") ?? 0]
    let topY = NSScreen.screens[0].frame.maxY - screen.frame.maxY
    let window = NSWindow(contentRect: NSRect(x: screen.frame.minX + 200, y: screen.frame.minY + 200, width: 600, height: 400), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
    window.title = "probe"
    window.backgroundColor = .black
    window.collectionBehavior = [.fullScreenPrimary]
    let panel = FreePanel(contentRect: NSRect(x: screen.frame.minX + 1332, y: screen.frame.maxY - 33, width: 114, height: 33), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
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
    panel.setFrame(NSRect(x: screen.frame.minX + 1332, y: screen.frame.maxY - 33, width: 114, height: 33), display: true)
    keep.append(contentsOf: [window, panel])
    func report(_ label: String) {
        let list = (CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]]) ?? []
        let bars = list.filter { ($0[kCGWindowName as String] as? String) == "Menubar" && ($0[kCGWindowOwnerName as String] as? String) == "Window Server" }
        let boxes = bars.compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
        let onScreen = bars.map { ($0[kCGWindowIsOnscreen as String] as? Bool) ?? false }
        log("\(label): Window Server 'Menubar' windows \(boxes.map { "y \(Int($0.minY)) h \(Int($0.height))" }) onscreen \(onScreen); visibleFrame top gap \(screen.frame.maxY - screen.visibleFrame.maxY); our cover visible: \(panel.occlusionState.contains(.visible)); full screen: \(window.styleMask.contains(.fullScreen)); ours: \(windows(ownedBy: "probe")); panel.frame \(panel.frame) panel.screen \(panel.screen?.localizedName ?? "nil")")
    }
    func shot(_ name: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-x", "-R\(Int(screen.frame.minX)),\(Int(topY)),1470,60", NSTemporaryDirectory() + "meniscus-shots/\(name).png"]
        try? p.run(); p.waitUntilExit()
    }
    report("before")
    window.makeKeyAndOrderFront(nil)
    window.setFrameOrigin(NSPoint(x: screen.frame.minX + 200, y: screen.frame.minY + 200))
    log("window screen: \(window.screen?.localizedName ?? "?") frame \(window.frame); target \(screen.localizedName) \(screen.frame); screens have separate spaces: \(NSScreen.screensHaveSeparateSpaces)")
    application.activate(ignoringOtherApps: true)
    after(1) { window.toggleFullScreen(nil) }
    after(4) {
        report("in full screen")
        panel.setFrame(NSRect(x: screen.frame.minX + 1332, y: screen.frame.maxY - 33, width: 114, height: 33), display: true)
        panel.orderFrontRegardless()
        after(0.7) { report("after re-placing the cover"); shot("fullscreen") }
    }
    after(5) { window.toggleFullScreen(nil) }
    after(8) { report("after leaving"); window.close(); panel.orderOut(nil); exit(0) }
case "backdrop":
    // probe backdrop [level]: an opaque pill at window level 24 (the menu bar's own,
    // default) or the level given, drawn across the status items for 4 s. Shows whether
    // the real items draw above a panel of ours at that level.
    let level = Int(CommandLine.arguments.dropFirst(2).first ?? "") ?? NSWindow.Level.mainMenu.rawValue
    let screen = NSScreen.screens[0]
    let rect = NSRect(x: 1040, y: screen.frame.maxY - 33, width: 420, height: 33)
    let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = NSWindow.Level(rawValue: level)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    let pill = NSView(frame: NSRect(origin: .zero, size: rect.size))
    pill.wantsLayer = true
    pill.layer?.backgroundColor = NSColor(red: 0.1, green: 0.6, blue: 0.3, alpha: 1).cgColor
    pill.layer?.cornerRadius = 12
    panel.contentView = pill
    panel.orderFrontRegardless()
    keep.append(panel)
    log("backdrop at level \(level) over x 1040–1460")
    after(4) { log("removed"); panel.orderOut(nil); exit(0) }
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
