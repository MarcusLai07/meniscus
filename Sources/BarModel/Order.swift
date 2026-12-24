// Which real item to move next (docs/ENGINE.md 4.9, D6 c): hidden items gather at the left end
// of the bar, so one cover holds them and they are the first to go into the system's overflow,
// and an item that is shown again goes back where it was. macOS keeps the order itself, so it is
// saved only once the person has arranged the items in Settings: then that is the order they are
// kept in, until they are dragged to another on the bar. Pure.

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
    /// The items of a bar that have a place in the order, from left to right. macOS's live activities have none.
    public static func placed(_ snapshot: BarSnapshot) -> [Item] {
        snapshot.items.filter { item in
            if case .overflow = item.kind { return false }
            if Wishes.isLiveActivity(item) { return false }
            return Arrange.onBar(item, snapshot.display.barRect)
        }
    }

    /// Apple's Battery, Control Center and Clock stay. So does an item known only by its place
    /// among its app's items (`#n`) when the app has several: moving one past another would
    /// swap their names, and with them what is hidden.
    public static func canMove(_ item: Item, among items: [Item]) -> Bool {
        guard Wishes.canHide(item), !Wishes.warnings.contains(item.id.owner) else { return false }
        guard item.id.key.hasPrefix("#") else { return true }
        return items.filter { $0.id.owner == item.id.owner && $0.id.key.hasPrefix("#") }.count == 1
    }

    /// The next move that brings a bar closer to what is wished, or nil when there is none.
    /// `stuck` items wouldn't move, so they stay covered where they are. Without `gather`, hidden
    /// items are arranged like the others.
    public static func next(_ snapshot: BarSnapshot, wishes: Wishes, gather: Bool = true, stuck: Set<ItemID> = []) -> Move? {
        let items = placed(snapshot)
        func movable(_ item: Item) -> Bool { !stuck.contains(item.id) && canMove(item, among: items) }
        if gather, let move = gathering(items, wishes: wishes, movable: movable) { return move }
        return arranging(items.filter { movable($0) && !(gather && wishes.isHidden($0)) }.map(\.id), by: wishes.order)
    }

    private static func gathering(_ items: [Item], wishes: Wishes, movable: (Item) -> Bool) -> Move? {
        // Items shown again go home first, so gathering doesn't move them twice.
        for item in items where movable(item) && !wishes.isHidden(item) && !wishes.order.contains(item.id) {
            guard let anchor = home(of: item.id, in: items, wishes: wishes) else { continue }
            let move = Move(item.id, .before, anchor)
            if !move.isDone(in: items.map(\.id)) { return move }
        }

        // A hidden warning stays where it is, and the others gather around it.
        guard let firstShown = items.firstIndex(where: { !wishes.isHidden($0) }),
              let lastHidden = items.lastIndex(where: { wishes.isHidden($0) && (movable($0) || Wishes.warnings.contains($0.id.owner)) }),
              lastHidden > firstShown else { return nil }
        let strays = items[firstShown...].filter { wishes.isHidden($0) && movable($0) }
        let inTheWay = items[..<lastHidden].filter { !wishes.isHidden($0) }
        // Fewer drags when one shown item was put among many hidden ones; the only way past a warning.
        if inTheWay.count < strays.count || strays.isEmpty, inTheWay.allSatisfy(movable) {
            return Move(inTheWay.last!.id, .after, items[lastHidden].id)
        }
        return strays.first.map { Move($0.id, .before, items[firstShown].id) }
    }

    /// The next of the fewest moves that put items in an order. The most that are in order already
    /// stay; the others join them one at a time, each right after the one it follows.
    static func arranging(_ items: [ItemID], by order: [ItemID]) -> Move? {
        let ranks = Dictionary(order.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        let placed = items.compactMap { id in ranks[id].map { (id: id, rank: $0) } }
        let staying = longestRise(placed.map(\.rank))
        guard let stray = placed.filter({ !staying.contains($0.rank) }).min(by: { $0.rank < $1.rank }) else { return nil }
        // Everything before it in the order is in its place by now.
        if let before = placed.filter({ $0.rank < stray.rank }).max(by: { $0.rank < $1.rank }) { return Move(stray.id, .after, before.id) }
        return placed.filter { staying.contains($0.rank) }.min { $0.rank < $1.rank }.map { Move(stray.id, .before, $0.id) }
    }

    /// The longest run of numbers that rise from left to right, with others between them.
    private static func longestRise(_ numbers: [Int]) -> Set<Int> {
        var best: [[Int]] = []
        for (index, number) in numbers.enumerated() {
            let before = numbers[..<index].indices.filter { numbers[$0] < number }.map { best[$0] }.max { $0.count < $1.count }
            best.append((before ?? []) + [number])
        }
        return Set(best.max { $0.count < $1.count } ?? [])
    }

    /// How items will sit once they are arranged: those in the order trade places among themselves.
    public static func arranged(_ items: [ItemID], by order: [ItemID]) -> [ItemID] {
        let here = Set(items)
        var known = order.filter(here.contains)[...]
        let ranked = Set(known)
        return items.map { ranked.contains($0) ? known.removeFirst() : $0 }
    }

    /// The order after items were put in another one, by hand or in Settings. Those that aren't on
    /// the bar now keep their place; new ones come in after the item to their left.
    public static func adopting(_ items: [ItemID], into order: [ItemID]) -> [ItemID] {
        var next = arranged(order, by: items)
        for (index, id) in items.enumerated() where !order.contains(id) {
            let left = index == 0 ? nil : next.firstIndex(of: items[index - 1])
            next.insert(id, at: left.map { $0 + 1 } ?? 0)
        }
        return next
    }

    /// Notes what sits left of each item on the bar with focus, for `crowdedOut`: the last read with an item in it says.
    public static func remember(_ snapshots: [BarSnapshot], in left: inout [ItemID: [ItemID]]) {
        guard let bar = snapshots.first(where: \.focused) else { return }
        let ids = placed(bar).map(\.id)
        for (index, id) in ids.enumerated() { left[id] = Array(ids[..<index]) }
    }

    /// Shown items macOS has no room for, as far as can be told. The bar with focus has its overflow closed, which lists
    /// nothing it holds; these are on no bar now, and their app is `running`. The overflow takes the leftmost, so what sat
    /// left of one when it was last read is gone too (`left`, from `remember`); one still there means it left the bar on its
    /// own. One never read in this run sits where the order puts it. macOS's own come and go with what they show, so they
    /// aren't guessed at, and its warning stays where it is. From left to right, those in the order first.
    public static func crowdedOut(_ snapshots: [BarSnapshot], left: [ItemID: [ItemID]], running: Set<String>, wishes: Wishes) -> [ItemID] {
        guard snapshots.first(where: \.focused)?.overflow == .collapsed else { return [] }
        let listed = Set(snapshots.flatMap(\.items).map(\.id))
        let read = left.keys.sorted { (left[$0]!.count, $0.description) < (left[$1]!.count, $1.description) }
        var taken = Set<ItemID>()
        return (wishes.order + read).filter { id in
            guard !id.owner.hasPrefix("com.apple."), running.contains(id.owner), !wishes.hidden.contains(id), !listed.contains(id)
            else { return false }
            let before = left[id] ?? Array(wishes.order.prefix { $0 != id })
            guard before.allSatisfy({ !listed.contains($0) || Wishes.warnings.contains($0.owner) }) else { return false }
            return taken.insert(id).inserted
        }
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
        // One that can't be moved is where it can be.
        return Set(items.filter { !wishes.isHidden($0) && wishes.homes[$0.id] != nil }.filter { item in
            let id = item.id
            guard !stuck.contains(id), !wishes.order.contains(id), canMove(item, among: items) else { return true }
            guard let anchor = home(of: id, in: items, wishes: wishes) else { return snapshot.overflow != .collapsed }
            return Move(id, .before, anchor).isDone(in: items.map(\.id))
        }.map(\.id))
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
