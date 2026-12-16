// Reads an app's menus through Accessibility (docs/ENGINE.md 4.7, research 007 A). The
// titles are read with every scan, one call each; a menu's entries only when our own menu is
// about to show them, because names, shortcuts and states change while the app runs.

import ApplicationServices
import BarModel
import CoreGraphics
import MeniscusAX
import Foundation

/// One title of an app's menu bar.
public struct MenuTitle {
    public var title: String
    /// Zero wide for a title the bar has no room to show.
    public var frame: CGRect
    public var element: AXUIElement
}

/// The menu bar of one app, as last read.
public struct MenuBarRead {
    public var pid: pid_t
    /// The Apple menu first (007 A).
    public var titles: [MenuTitle]

    /// Help, which is last by convention. Nothing in Accessibility marks it, and its search
    /// field is only there once it opens.
    public var help: Int? { titles.count > 1 ? titles.count - 1 : nil }
}

public enum MenuReader {
    /// The titles of an app's menu bar, the Apple menu first.
    public static func titles(pid: pid_t, timeout: Float = 0.25) -> [MenuTitle] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, timeout)
        guard let bar = axElement(app, kAXMenuBarAttribute as String) else { return [] }
        AXUIElementSetMessagingTimeout(bar, timeout)
        var out: [MenuTitle] = []
        for element in axChildren(bar) {
            AXUIElementSetMessagingTimeout(element, timeout)
            let values = values(element, [kAXTitleAttribute, kAXPositionAttribute, kAXSizeAttribute])
            guard let frame = frame(values[kAXPositionAttribute], values[kAXSizeAttribute]) else { continue }
            out.append(MenuTitle(title: values[kAXTitleAttribute] as? String ?? "", frame: frame, element: element))
        }
        return out
    }

    private static let entryAttributes = [
        kAXRoleAttribute, kAXTitleAttribute, kAXEnabledAttribute, kAXChildrenAttribute,
        kAXMenuItemCmdCharAttribute, kAXMenuItemCmdGlyphAttribute, kAXMenuItemCmdModifiersAttribute,
        kAXMenuItemMarkCharAttribute,
    ]

    /// The entries of the menu under a title, or under an entry with a submenu, read now. One
    /// call per entry. Gives up after `budget` seconds or at the first entry that doesn't
    /// answer, so an app that hangs can't hold our menu for long.
    public static func entries(under element: AXUIElement, budget: TimeInterval = 0.4)
        -> [(entry: MenuEntry, element: AXUIElement)]
    {
        let start = Date()
        AXUIElementSetMessagingTimeout(element, 0.15)
        guard let menu = axChildren(element).first(where: { role($0) == kAXMenuRole }) else { return [] }
        AXUIElementSetMessagingTimeout(menu, 0.15)
        var out: [(entry: MenuEntry, element: AXUIElement)] = []
        for child in axChildren(menu) {
            guard Date().timeIntervalSince(start) < budget else { break }
            AXUIElementSetMessagingTimeout(child, 0.15)
            let values = values(child, entryAttributes)
            guard !values.isEmpty else { break }
            out.append((entry(values), child))
        }
        return out
    }

    private static func entry(_ values: [String: AnyObject]) -> MenuEntry {
        let title = values[kAXTitleAttribute] as? String ?? ""
        var kind: MenuEntry.Kind = values[kAXRoleAttribute] as? String == kAXMenuItemRole ? .item : .other
        var hasSubmenu = false
        for child in (values[kAXChildrenAttribute] as? [AXUIElement]) ?? [] {
            AXUIElementSetMessagingTimeout(child, 0.15)
            if role(child) == kAXMenuRole { hasSubmenu = true } else { kind = .other }
        }
        // A separator is an entry with nothing in it (007 A).
        if kind == .item, title.isEmpty, !hasSubmenu { kind = .separator }
        let bits = (values[kAXMenuItemCmdModifiersAttribute] as? NSNumber)?.intValue
        let shortcut = MenuShortcut(
            char: values[kAXMenuItemCmdCharAttribute] as? String,
            glyph: (values[kAXMenuItemCmdGlyphAttribute] as? NSNumber)?.intValue,
            modifiers: bits
        )
        return MenuEntry(
            kind: kind, title: title,
            enabled: (values[kAXEnabledAttribute] as? NSNumber)?.boolValue ?? true,
            checked: !((values[kAXMenuItemMarkCharAttribute] as? String) ?? "").isEmpty,
            shortcut: shortcut, modifiers: MenuShortcut.modifiers(bits), hasSubmenu: hasSubmenu
        )
    }

    private static func role(_ element: AXUIElement) -> String? {
        axString(element, kAXRoleAttribute as String)
    }

    /// Several attributes in one call; missing ones are left out.
    private static func values(_ element: AXUIElement, _ attributes: [String]) -> [String: AnyObject] {
        var raw: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(element, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &raw)
            == .success, let list = raw as? [AnyObject]
        else { return [:] }
        var out: [String: AnyObject] = [:]
        for (name, value) in zip(attributes, list) {
            if CFGetTypeID(value) == AXValueGetTypeID(), AXValueGetType(value as! AXValue) == .axError { continue }
            out[name] = value
        }
        return out
    }

    private static func frame(_ position: AnyObject?, _ size: AnyObject?) -> CGRect? {
        guard let position, let size,
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var point = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &extent)
        else { return nil }
        return CGRect(origin: point, size: extent)
    }
}
