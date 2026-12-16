// observe: a read-only look at the menu bar.
//
// Prints, for each display, its menu bar size and notch; the windows macOS
// reports near the top of the screen; and, if Accessibility is allowed, every
// status item each app reports, plus where the front app's menus end.
//
// It uses only public APIs (AppKit, CoreGraphics, Accessibility) and changes
// nothing. It never asks for a permission: without Accessibility it says so
// and skips those sections.

import AppKit
import ApplicationServices
import CoreGraphics
import MeniscusAX

func rect(_ r: CGRect) -> String {
    String(format: "x %7.1f–%7.1f  y %6.1f  w %6.1f  h %5.1f", r.minX, r.maxX, r.minY, r.width, r.height)
}

// MARK: 1. Displays

print("== displays ==")
for (index, screen) in NSScreen.screens.enumerated() {
    let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    let barHeight = screen.frame.maxY - screen.visibleFrame.maxY
    var line = "display \(index) (id \(id)): frame \(Int(screen.frame.width))x\(Int(screen.frame.height)) at (\(Int(screen.frame.minX)), \(Int(screen.frame.minY)))"
    line += ", scale \(screen.backingScaleFactor)"
    line += ", bar+insets top \(barHeight) pt, safe-area top \(screen.safeAreaInsets.top) pt"
    print(line)
    if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
        print("  notch: left area ends at x \(left.maxX), right area starts at x \(right.minX) (notch \(right.minX - left.maxX) pt wide)")
    } else {
        print("  notch: none")
    }
}
print("status bar thickness (NSStatusBar.system): \(NSStatusBar.system.thickness) pt")

// MARK: 2. Windows near the top of the screen

print("\n== windows in the top 60 pt, layer 20 and above (CGWindowList) ==")
let options: CGWindowListOption = [.optionOnScreenOnly]
let windows = (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]) ?? []
var shown = 0
for window in windows {
    guard let layer = window[kCGWindowLayer as String] as? Int, layer >= 20,
          let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
          let bounds = CGRect(dictionaryRepresentation: boundsDict),
          bounds.minY < 60, bounds.height <= 60
    else { continue }
    let owner = window[kCGWindowOwnerName as String] as? String ?? "?"
    let pid = window[kCGWindowOwnerPID as String] as? Int ?? 0
    let name = window[kCGWindowName as String] as? String ?? ""
    let id = window[kCGWindowNumber as String] as? Int ?? 0
    print("layer \(String(format: "%2d", layer))  \(rect(bounds))  [\(owner) pid \(pid) win \(id)] \(name)")
    shown += 1
}
if shown == 0 { print("(none)") }

// MARK: 3. Status items through Accessibility

print("\n== status items (Accessibility) ==")
guard AXIsProcessTrusted() else {
    print("Accessibility is not allowed for this process, so status items and app menus can't be read.")
    print("(Not asking for it. Allow the app you run this from in System Settings › Privacy & Security › Accessibility.)")
    exit(0)
}

struct Item {
    var app: String
    var pid: pid_t
    var title: String
    var identifier: String
    var frame: CGRect
}

var items: [Item] = []
for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited || app.bundleIdentifier?.hasPrefix("com.apple.") == true {
    let element = AXUIElementCreateApplication(app.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 0.2)
    guard let extras = axElement(element, "AXExtrasMenuBar") else { continue }
    for child in axChildren(extras) {
        guard let frame = axFrame(child) else { continue }
        let title = axString(child, kAXTitleAttribute as String) ?? axString(child, kAXDescriptionAttribute as String) ?? ""
        var identifier = axString(child, kAXIdentifierAttribute as String) ?? ""
        // MenuBarAgent draws Apple's items as hosting views whose one child
        // belongs to the real owner, so name the owner and the child's own labels.
        if let inner = axChildren(child).first {
            var innerPID: pid_t = 0
            AXUIElementGetPid(inner, &innerPID)
            let owner = NSRunningApplication(processIdentifier: innerPID)
            let label = axString(inner, kAXTitleAttribute as String) ?? axString(inner, kAXDescriptionAttribute as String) ?? ""
            let innerID = axString(inner, kAXIdentifierAttribute as String) ?? ""
            identifier += " -> hosted by \(owner?.localizedName ?? "pid \(innerPID)") (\(owner?.bundleIdentifier ?? "?")) label \"\(label)\" id \"\(innerID)\""
        }
        items.append(Item(app: app.localizedName ?? app.bundleIdentifier ?? "?", pid: app.processIdentifier, title: title, identifier: identifier, frame: frame))
    }
}
items.sort { $0.frame.minX < $1.frame.minX }
for item in items {
    print("\(rect(item.frame))  [\(item.app) pid \(item.pid)] \"\(item.title)\" \(item.identifier)")
}
print("\(items.count) items")

// With --attrs, every attribute of every item, to see what tells items apart.
if CommandLine.arguments.contains("--attrs") {
    print("\n== item attributes ==")
    for app in NSWorkspace.shared.runningApplications {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2)
        guard let extras = axElement(element, "AXExtrasMenuBar") else { continue }
        for child in axChildren(extras) {
            var names: CFArray?
            guard AXUIElementCopyAttributeNames(child, &names) == .success, let names = names as? [String] else { continue }
            print("[\(app.localizedName ?? "?")]")
            for name in names.sorted() where name != "AXParent" && name != "AXTopLevelUIElement" && name != "AXWindow" {
                var value: CFTypeRef?
                _ = AXUIElementCopyAttributeValue(child, name as CFString, &value)
                let text = value.map { String(describing: $0) } ?? "nil"
                print("    \(name) = \(text.prefix(80))")
            }
        }
    }
}

// MARK: 4. Where the front app's menus end

print("\n== front app's menus (Accessibility) ==")
if let front = NSWorkspace.shared.frontmostApplication {
    let element = AXUIElementCreateApplication(front.processIdentifier)
    AXUIElementSetMessagingTimeout(element, 0.5)
    if let bar = axElement(element, kAXMenuBarAttribute as String) {
        let titles = axChildren(bar).compactMap { child -> (String, CGRect)? in
            guard let frame = axFrame(child) else { return nil }
            return (axString(child, kAXTitleAttribute as String) ?? "", frame)
        }
        print("front app: \(front.localizedName ?? "?")  (\(titles.count) menus)")
        for (title, frame) in titles { print("  \(rect(frame))  \(title)") }
        if let end = titles.map({ $0.1.maxX }).max() { print("  menus end at x \(end)") }
    } else {
        print("front app: \(front.localizedName ?? "?") has no readable menu bar")
    }
}
