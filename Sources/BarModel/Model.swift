// The bar as data: displays, items and snapshots. Pure: no AppKit and no system calls.
//
// Every rectangle here is in global screen points with a top-left origin on the primary
// display, the way Accessibility and the window list report them.

import CoreGraphics
import Foundation

public struct DisplayInfo: Hashable, Sendable {
    public var id: UInt32
    /// The whole display.
    public var frame: CGRect
    public var barHeight: CGFloat
    /// The notch's horizontal extent in global x, if the display has one.
    public var notch: ClosedRange<CGFloat>?

    public init(id: UInt32, frame: CGRect, barHeight: CGFloat, notch: ClosedRange<CGFloat>? = nil) {
        self.id = id
        self.frame = frame
        self.barHeight = barHeight
        self.notch = notch
    }

    public var barRect: CGRect {
        CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: barHeight)
    }

    /// Where items can sit: from the notch's right edge (or the display's left edge) to the
    /// right edge.
    public var itemArea: ClosedRange<CGFloat> {
        (notch?.upperBound ?? frame.minX)...frame.maxX
    }
}

/// A stable name for an item across scans: its owner and its Accessibility identifier, or
/// its place among that owner's items when it has none (research 002: elements get
/// recreated, so the element itself is no identity).
public struct ItemID: Hashable, Sendable, Codable, CustomStringConvertible {
    public var owner: String
    public var key: String

    public init(owner: String, key: String) {
        self.owner = owner
        self.key = key
    }

    public var description: String { "\(owner)/\(key)" }
}

public enum Kind: Hashable, Sendable {
    /// Apple's own item, by the name after `com.apple.menuextra.` (battery, clock, ...).
    case apple(String)
    /// The system's overflow indicator (research 006 D).
    case overflow(expanded: Bool)
    case thirdParty

    public static let battery = Kind.apple("battery")
    public static let controlCenter = Kind.apple("controlcenter")
    public static let clock = Kind.apple("clock")
}

public enum Source: Hashable, Sendable {
    /// Read from Accessibility, which describes only the display with focus (005 A).
    case read
    /// Placed at the same distance from the right edge as on the display that was read.
    case inferred
}

/// One item as the scanner saw it, before it has an identity.
public struct RawItem: Hashable, Sendable {
    public var owner: String
    public var pid: Int32
    public var identifier: String?
    public var title: String
    public var frame: CGRect

    public init(owner: String, pid: Int32, identifier: String?, title: String = "", frame: CGRect) {
        self.owner = owner
        self.pid = pid
        self.identifier = identifier
        self.title = title
        self.frame = frame
    }
}

public struct Item: Hashable, Sendable {
    public var id: ItemID
    public var pid: Int32
    public var title: String
    public var frame: CGRect
    public var source: Source
    public var kind: Kind

    public init(id: ItemID, pid: Int32, title: String, frame: CGRect, source: Source, kind: Kind) {
        self.id = id
        self.pid = pid
        self.title = title
        self.frame = frame
        self.source = source
        self.kind = kind
    }
}

public enum OverflowState: Hashable, Sendable {
    case none, collapsed, expanded
}

/// What one display's bar holds at one moment.
public struct BarSnapshot: Hashable, Sendable {
    public var display: DisplayInfo
    /// True for the display Accessibility described.
    public var focused: Bool
    /// Sorted by `frame.minX`.
    public var items: [Item]
    /// The front app's menus, Apple menu included, as a span of global x.
    public var menus: ClosedRange<CGFloat>?

    public init(display: DisplayInfo, focused: Bool, items: [Item], menus: ClosedRange<CGFloat>?) {
        self.display = display
        self.focused = focused
        self.items = items.sorted { $0.frame.minX < $1.frame.minX }
        self.menus = menus
    }

    public func item(_ kind: Kind) -> Item? { items.first { $0.kind == kind } }

    public var overflow: OverflowState {
        for item in items {
            if case let .overflow(expanded) = item.kind { return expanded ? .expanded : .collapsed }
        }
        return .none
    }
}
