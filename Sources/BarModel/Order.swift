// Which real item to move next (docs/ENGINE.md 4.9, D6 c): hidden items gather at the left end
// of the bar, so one cover holds them and they are the first to go into the system's overflow,
// and an item that is shown again goes back where it was. macOS keeps the order itself, so
// nothing else is saved. Pure.

import CoreGraphics

/// One item to put directly beside another.
public struct Move: Hashable, Sendable {
    public enum Side: Hashable, Sendable { case before, after }

    public var item: ItemID
    public var side: Side
    public var anchor: ItemID

    public init(_ item: ItemID, _ side: Side, _ anchor: ItemID) {
        self.item = item
        self.side = side
        self.anchor = anchor
    }

    /// Whether the item sits directly beside the anchor, in items from left to right.
    public func isDone(in order: [ItemID]) -> Bool {
        guard let at = order.firstIndex(of: item), let other = order.firstIndex(of: anchor) else { return false }
        return side == .before ? at + 1 == other : other + 1 == at
    }
}

public enum Order {
    /// The items of a bar that have a place in the order, from left to right.
    public static func placed(_ snapshot: BarSnapshot) -> [Item] {
        snapshot.items.filter { item in
            if case .overflow = item.kind { return false }
            return Arrange.onBar(item, snapshot.display.barRect)
        }
    }

    /// Apple's Battery, Control Center and Clock stay. So does an item known only by its place
    /// among its app's items (`#n`) when the app has several: moving one past another would
    /// swap their names, and with them what is hidden.
    public static func canMove(_ item: Item, among items: [Item]) -> Bool {
        guard Wishes.canHide(item) else { return false }
        guard item.id.key.hasPrefix("#") else { return true }
        return items.filter { $0.id.owner == item.id.owner && $0.id.key.hasPrefix("#") }.count == 1
    }

    /// The next move that brings a bar closer to what is wished, or nil when there is none.
    /// `stuck` items wouldn't move, so they stay covered where they are.
    public static func next(_ snapshot: BarSnapshot, wishes: Wishes, stuck: Set<ItemID> = []) -> Move? {
        let items = placed(snapshot)
        func movable(_ item: Item) -> Bool { !stuck.contains(item.id) && canMove(item, among: items) }

        // Items shown again go home first, so gathering doesn't move them twice.
        for item in items where movable(item) && !wishes.isHidden(item) {
            guard let anchor = home(of: item.id, in: items, wishes: wishes) else { continue }
            let move = Move(item.id, .before, anchor)
            if !move.isDone(in: items.map(\.id)) { return move }
        }

        guard let firstShown = items.firstIndex(where: { !wishes.isHidden($0) }),
              let lastHidden = items.lastIndex(where: { wishes.isHidden($0) && movable($0) }),
              lastHidden > firstShown else { return nil }
        let strays = items[firstShown...].filter { wishes.isHidden($0) && movable($0) }
        let inTheWay = items[..<lastHidden].filter { !wishes.isHidden($0) }
        // Fewer drags when one shown item was put among many hidden ones.
        if inTheWay.count < strays.count, inTheWay.allSatisfy(movable) {
            return Move(inTheWay.last!.id, .after, items[lastHidden].id)
        }
        return Move(strays.first!.id, .before, items[firstShown].id)
    }

    /// What an item sits before: the first shown item to its right, to remember when it is
    /// about to be hidden.
    public static func neighbour(of id: ItemID, on snapshot: BarSnapshot, wishes: Wishes) -> ItemID? {
        let items = placed(snapshot)
        guard let at = items.firstIndex(where: { $0.id == id }) else { return nil }
        return items[(at + 1)...].first { !wishes.isHidden($0) }?.id
    }

    /// Items shown again that need nothing more: back home, or with a home that is gone.
    public static func settledHomes(_ snapshot: BarSnapshot, wishes: Wishes, stuck: Set<ItemID> = []) -> Set<ItemID> {
        let items = placed(snapshot)
        return Set(items.filter { !wishes.isHidden($0) && wishes.homes[$0.id] != nil }.map(\.id).filter { id in
            guard !stuck.contains(id) else { return true }
            guard let anchor = home(of: id, in: items, wishes: wishes) else { return snapshot.overflow != .collapsed }
            return Move(id, .before, anchor).isDone(in: items.map(\.id))
        })
    }

    /// The item to go back before. A neighbour hidden since stands for the one it sat before.
    private static func home(of id: ItemID, in items: [Item], wishes: Wishes) -> ItemID? {
        var anchor = wishes.homes[id]
        var seen: Set<ItemID> = [id]
        while let next = anchor, seen.insert(next).inserted {
            if let item = items.first(where: { $0.id == next }), !wishes.isHidden(item) { return next }
            anchor = wishes.homes[next]
        }
        return nil
    }
}
