// The Windows widget's switcher (docs/widgets/windows.md): in which order the windows come, which one is chosen, what a key
// does, how many fit, and which entry of the window list each window is. Pure.

import CoreGraphics

public struct SwitcherEntry: Hashable, Sendable {
    public var key: Int
    /// Its place from the front among what is on screen; nil when it isn't.
    public var depth: Int?
    /// Minimised, or its app is hidden.
    public var isAway: Bool

    public init(key: Int, depth: Int?, isAway: Bool) { (self.key, self.depth, self.isAway) = (key, depth, isAway) }
}

/// The order of use, kept while the app runs and nowhere else.
public struct SwitcherOrder: Sendable {
    private var stamps: [Int: Int] = [:]
    private var count = 0

    public init() {}

    public mutating func used(_ key: Int) {
        count += 1
        stamps[key] = count
        // Closed windows leave their mark behind.
        if stamps.count > 400 { stamps = stamps.filter { $0.value > count - 200 } }
    }

    /// The one in front, then by when they were used, then as they lie from the front; those that are away come last.
    public func ordered(_ entries: [SwitcherEntry], front: Int?) -> [Int] {
        func rank(_ entry: SwitcherEntry) -> (Int, Int, Int, Int) {
            (entry.isAway ? 1 : 0, entry.key == front ? 0 : 1, -(stamps[entry.key] ?? 0), entry.depth ?? Int.max)
        }
        return entries.enumerated().sorted { one, two in
            let (a, b) = (rank(one.element), rank(two.element))
            return a == b ? one.offset < two.offset : a < b
        }.map(\.element.key)
    }
}

/// Which window is chosen, while the list may still be coming.
public struct SwitcherPick: Sendable {
    public private(set) var keys: [Int] = []
    /// Presses on top of the first, while nothing was pointed at.
    private var steps = 0
    /// The one pointed at, or stepped to from there.
    private var held: Int?
    /// The first in the list is the window in front now, so the first press goes to the second.
    private var hasFront = true

    public init() {}

    public var index: Int? {
        guard !keys.isEmpty else { return nil }
        if let held, let at = keys.firstIndex(of: held) { return at }
        return Self.wrap((hasFront ? 1 : 0) + steps, keys.count)
    }

    public var key: Int? { index.map { keys[$0] } }

    private static func wrap(_ index: Int, _ count: Int) -> Int { ((index % count) + count) % count }

    public mutating func list(_ keys: [Int], hasFront: Bool) { (self.keys, self.hasFront) = (keys, hasFront) }

    public mutating func step(_ by: Int) {
        if let held, let at = keys.firstIndex(of: held) { self.held = keys[Self.wrap(at + by, keys.count)] } else { steps += by }
    }

    /// A row up or down, staying within the list.
    public mutating func row(_ by: Int, columns: Int) {
        guard let index, columns > 0 else { return }
        let next = index + by * columns
        if keys.indices.contains(next) { held = keys[next] } else if by > 0, index / columns < (keys.count - 1) / columns { held = keys.last }
    }

    public mutating func point(at key: Int) { if keys.contains(key) { held = key } }

    /// Closed, or its app hidden: the choice stays where it was.
    public mutating func remove(_ gone: Set<Int>) {
        guard let index else { return }
        let before = keys.prefix(index).count { gone.contains($0) }
        keys.removeAll { gone.contains($0) }
        held = keys.isEmpty ? nil : keys[min(index - before, keys.count - 1)]
    }
}

public enum SwitcherKey: Equatable, Sendable {
    case next, previous, up, down, go, cancel, close, hideApp
    /// Taken, and nothing comes of it.
    case nothing

    /// `code`: the virtual key code. `letter`: what the key says without ⌥.
    public static func read(code: Int, letter: String?, shift: Bool) -> SwitcherKey {
        switch code {
        case 48: return shift ? .previous : .next
        case 124: return .next
        case 123: return .previous
        case 125: return .down
        case 126: return .up
        case 53: return .cancel
        case 36, 76: return .go
        default: break
        }
        let typed = letter?.lowercased()
        // A keyboard without Latin letters says something else; then the key's place counts.
        let latin = typed?.first.map { $0.isASCII && $0.isLetter } ?? false
        if latin ? typed == "w" : code == 13 { return .close }
        if latin ? typed == "m" : code == 46 { return .hideApp }
        return .nothing
    }
}

public enum SwitcherGrid {
    public static let most = 6

    public static func columns(_ count: Int, width: CGFloat, cell: CGFloat, gap: CGFloat) -> Int {
        max(1, min(count, most, Int((width + gap) / (cell + gap))))
    }

    /// The entries that show: whole rows, with the chosen one among them.
    public static func shown(_ count: Int, chosen: Int, columns: Int, rows: Int) -> Range<Int> {
        let columns = max(columns, 1), rows = max(rows, 1), all = (count + columns - 1) / columns
        let first = max(0, min(chosen / columns - rows + 1, all - rows))
        return min(first * columns, count) ..< min((first + rows) * columns, count)
    }
}

public enum WindowMatch {
    /// For each of an app's windows as Accessibility has them, front to back, its number in the window list; nil where it
    /// can't be told. `listed`: the app's entries of that list, front to back.
    public static func numbers(of told: [(title: String, frame: CGRect)], in listed: [AppWindow]) -> [Int?] {
        var numbers = [Int?](repeating: nil, count: told.count), taken = Set<Int>()
        // What is on screen first: apps keep others around, often in the same place.
        for among in [listed.filter(\.onScreen), listed] {
            for window in among where !taken.contains(window.id) {
                guard let at = AppWindow.index(of: window.id, in: among, among: told), numbers[at] == nil else { continue }
                numbers[at] = window.id
                taken.insert(window.id)
            }
        }
        // One left of each, as a window in Stage Manager's strip, is that one.
        let left = numbers.indices.filter { numbers[$0] == nil }, spare = listed.filter { $0.onScreen && !taken.contains($0.id) }
        if left.count == 1, spare.count == 1 { numbers[left[0]] = spare[0].id }
        return numbers
    }

    /// Whether a window is on a desktop that doesn't show. `desktops`: the windows on each. One that shows has some window
    /// on screen.
    public static func isElsewhere(_ number: Int, onScreen: Set<Int>, desktops: [Int: Set<Int>]) -> Bool {
        guard !onScreen.contains(number) else { return false }
        let holding = desktops.values.filter { $0.contains(number) }
        return !holding.isEmpty && !holding.contains { !$0.isDisjoint(with: onScreen) }
    }
}
