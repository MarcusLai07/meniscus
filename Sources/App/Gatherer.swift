// Decides when a real item may be moved (docs/ENGINE.md 4.9). `Order` says what to move and
// `Mover` does it; this waits for a quiet moment, takes one move at a time, reads the bar again
// after each, and gives up on an item that won't move.

import AppKit
import BarModel
import Engine

final class Gatherer {
    /// Hidden items go to the left end. Without it, items only take the order they were given.
    var gather = true { didSet { if gather != oldValue { reset() } } }
    /// Nothing of ours or the system's is open and the bar is in its place.
    var isClear: (BarSnapshot) -> Bool = { _ in false }
    /// Windows of other apps over the bars: a drag must not start on one.
    var others: () -> [CGRect] = { [] }
    var ourWindows: () -> [NSWindow] = { [] }
    /// Nobody is using what the overflow let out: no menu is open, and the reveal bar doesn't list it.
    var isUnused: () -> Bool = { true }
    /// The bar whose overflow is open for this, to be covered meanwhile, or none any more.
    var onOverflow: (UInt32?) -> Void = { _ in }
    /// Items that are back home, whose homes can be forgotten.
    var onSettled: (Set<ItemID>) -> Void = { _ in }
    /// Items were dragged to another order by hand, which is the one to keep from now on.
    var onArranged: ([ItemID]) -> Void = { _ in }

    private let observer: Observer
    private let actuator: Actuator
    private let mover = Mover()
    private var wishes = Wishes()
    private var moving = false
    private var lastMove = Date.distantPast
    private var pointer = (place: CGPoint.zero, since: Date.distantPast)
    private var retry: Timer?
    private var fails: [ItemID: Int] = [:]
    private var moves: [(id: ItemID, time: Date)] = []
    private var stuck: Set<ItemID> = []
    /// Items that couldn't be tried, such as a hung app's, and when to look at them again.
    private var resting: [ItemID: Date] = [:]
    /// A bar whose overflow we opened to reach what it holds, to close again (D3).
    private(set) var expanded: UInt32? { didSet { if expanded != oldValue { onOverflow(expanded) } } }
    private var opened = Date.distantPast
    /// Bars whose overflow was opened for these wishes: it changes with every app's menus, and
    /// must not open each time.
    private var looked: Set<UInt32> = []
    /// How often it was closed with a move still waiting, to be opened again for it.
    private var putOff = 0
    /// Each bar's items as last seen while nothing of ours was moving them.
    private var last: [UInt32: [ItemID]] = [:]

    init(observer: Observer, actuator: Actuator) {
        self.observer = observer
        self.actuator = actuator
    }

    func update(wishes: Wishes) {
        guard wishes != self.wishes else { return }
        // Only a new wish is worth another try with items that wouldn't move.
        if wishes.hidden != self.wishes.hidden || wishes.order != self.wishes.order { reset() }
        self.wishes = wishes
        consider()
    }

    private func reset() {
        (fails, moves, stuck, looked, resting, putOff) = ([:], [], [], [], [:], 0)
    }

    /// Looks at the bar with focus and takes the next step, if there is one and it is a good
    /// moment; otherwise tries again shortly.
    func consider() {
        guard !moving, let bar = observer.snapshots.first(where: \.focused) else { return }
        guard gather || !wishes.order.isEmpty || expanded != nil else { return setRetry(false) }
        followHand(on: bar)
        let settled = Order.settledHomes(bar, wishes: wishes, stuck: stuck)
        if !settled.isEmpty {
            for id in settled { wishes.homes[id] = nil }
            onSettled(settled)
        }
        let open = gather && bar.overflow == .collapsed && mayReachMore(bar) && !looked.contains(bar.display.id)
        resting = resting.filter { $0.value > Date() }
        let move = open ? nil : Order.next(bar, wishes: wishes, gather: gather, stuck: stuck.union(resting.keys))
        // An app that started since is listed a little later than the others. A move that has to wait
        // long for its quiet moment opens it again.
        let held = expanded == bar.display.id ? Date().timeIntervalSince(opened) : 0
        let close = (move == nil && held > 1.5) || (held > 6 && Date().timeIntervalSince(lastMove) > 6)
        guard open || expanded == bar.display.id || move != nil else { return setRetry(false) }
        setRetry(true)
        // Closing it needs no quiet moment: it only must not take an open menu, the reveal bar's icons or a drag with it.
        guard close ? isUnused() && !isDown : isQuiet && isClear(bar) else { return }

        if open {
            moving = true
            looked.insert(bar.display.id)
            opened = Date()
            expanded = bar.display.id
            actuator.setOverflow(open: true) { _ in
                // Its icons are on their way for half a second (006 D).
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.readAgain() }
            }
        } else if close {
            moving = true
            if move != nil, putOff < 3 {
                putOff += 1
                looked.remove(bar.display.id)
            }
            actuator.setOverflow(open: false) { closed in
                if !closed { print("macOS's overflow didn't close") }
                self.expanded = nil
                self.readAgain()
            }
        } else if let move {
            carryOut(move, on: bar)
        }
    }

    /// The same items in another order, and not by us: someone held ⌘ and dragged one. An app that
    /// starts or quits changes which items there are, and then the order they were given holds.
    private func followHand(on bar: BarSnapshot) {
        let now = Order.placed(bar).map(\.id), before = last[bar.display.id]
        last[bar.display.id] = now
        guard !wishes.order.isEmpty, let before, before != now, Set(before) == Set(now) else { return }
        wishes.order = Order.adopting(now, into: wishes.order)
        onArranged(wishes.order)
    }

    private func carryOut(_ move: Move, on bar: BarSnapshot) {
        let items = Order.placed(bar)
        guard let item = items.first(where: { $0.id == move.item }), bar.focused, item.source == .read else { return }
        let start = CGPoint(x: item.frame.midX, y: item.frame.midY)
        guard !others().contains(where: { $0.insetBy(dx: -4, dy: -4).contains(start) }) else { return }
        moving = true
        observer.paused = true
        let places = observer.places.filter { id, _ in items.contains { $0.id == id } }
        mover.dryRun = actuator.dryRun
        mover.perform(move, places: places, through: ourWindows()) { [weak self] outcome in
            guard let self else { return }
            self.note(move.item, outcome)
            self.observer.paused = false
            self.readAgain()
        }
    }

    private func readAgain() {
        lastMove = Date()
        observer.refresh(full: true)
        // The read takes 20–50 ms. One that changes nothing calls nobody.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            self.moving = false
            self.last = [:]
            self.consider()
        }
    }

    /// Two misses in a row, or five moves in ten minutes (another app is putting it back),
    /// and the item is left alone.
    private func note(_ id: ItemID, _ outcome: Mover.Outcome) {
        guard outcome != .notTried else {
            resting[id] = Date().addingTimeInterval(5)
            return DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) { self.consider() }
        }
        fails[id] = outcome == .done ? 0 : fails[id, default: 0] + 1
        moves = moves.filter { $0.time > Date().addingTimeInterval(-600) } + [(id, Date())]
        if fails[id]! >= 2 || moves.filter({ $0.id == id }).count >= 5 {
            stuck.insert(id)
            print("an item won't stay where it was moved, so it is left where it is: \(id)")
        }
    }

    /// Hidden items that show on a bar with more in its overflow, or one to take home that
    /// may be in there.
    private func mayReachMore(_ bar: BarSnapshot) -> Bool {
        let items = Order.placed(bar)
        return items.contains { wishes.isHidden($0) && !stuck.contains($0.id) && Order.canMove($0, among: items) }
            || wishes.homes.keys.contains { !wishes.hidden.contains($0) && !stuck.contains($0) }
    }

    /// No button down, no typing, and the mouse still for a moment, unless we have just moved it. The
    /// system's own count of seconds since an event is refreshed only every half second or so
    /// (010), so the pointer's place is compared instead.
    private var isQuiet: Bool {
        let place = NSEvent.mouseLocation
        if place != pointer.place { pointer = (place, Date()) }
        if isDown { return false }
        if Date().timeIntervalSince(lastMove) < 1.5 { return true }
        guard Date().timeIntervalSince(pointer.since) > 0.6 else { return false }
        let types: [CGEventType] = [.leftMouseUp, .rightMouseUp, .scrollWheel, .keyDown]
        return types.allSatisfy { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) > 1.2 }
    }

    private var isDown: Bool {
        [CGMouseButton.left, .right, .center].contains { CGEventSource.buttonState(.hidSystemState, button: $0) }
    }

    private func setRetry(_ on: Bool) {
        guard on != (retry != nil) else { return }
        retry?.invalidate()
        retry = on ? Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { [weak self] _ in self?.consider() } : nil
    }

    func stop() { setRetry(false) }
}
