// Liquid's outline (docs/THEMES.md): a piece hangs from the screen's top edge, and its sides follow what is beside it. Worked
// out for a whole bar at once, so that two windows draw one body. No piece changes its place or width by it. Pure.

import CoreGraphics
import Foundation

public enum Side: Hashable, Sendable {
    /// Widens into the screen's edge, like water climbing glass.
    case flare
    case straight
    /// Runs on for so many points, to where the next piece does: the middle of the gap, or as `BarPieces` shares it out.
    case joined(CGFloat)
    /// Runs on for so many points, into the notch or the screen's end.
    case wall(CGFloat)
}

public struct Sides: Hashable, Sendable {
    public var left: Side, right: Side

    public init(left: Side, right: Side) { (self.left, self.right) = (left, right) }
}

public enum Outline {
    static let corner: CGFloat = 13, flare: CGFloat = 10
    /// Pieces nearer than this run together.
    static let near: CGFloat = 20
    /// Where the notch between joined pieces ends, as a part of the way from the bar's top to their lower edge.
    static let notch: CGFloat = 22.0 / 30

    /// One for each piece, in the order they came. `bare`: real icons with no piece behind them, which nothing may reach over.
    public static func sides(of pieces: [CGRect], on display: DisplayInfo, bare: [CGRect] = []) -> [Sides] {
        let order = pieces.indices.sorted { pieces[$0].minX < pieces[$1].minX }
        var all = pieces.map { _ in Sides(left: .flare, right: .flare) }
        for (place, index) in order.enumerated() {
            let piece = pieces[index]
            if place + 1 < order.count, pieces[order[place + 1]].minX - piece.maxX < near {
                let gap = max(pieces[order[place + 1]].minX - piece.maxX, 0), half = (gap / 2).rounded(.down)
                all[index].right = .joined(half)
                all[order[place + 1]].left = .joined(gap - half)
            }
            let walls = [display.frame.minX, display.frame.maxX] + (display.notch.map { [$0.lowerBound, $0.upperBound] } ?? [])
            if all[index].left == .flare {
                if let gap = walls.map({ piece.minX - $0 }).first(where: { 0 ..< flare ~= $0 }) { all[index].left = .wall(gap) }
                else if bare.contains(where: { $0.minX < piece.minX && $0.maxX > piece.minX - flare }) { all[index].left = .straight }
            }
            if all[index].right == .flare {
                if let gap = walls.map({ $0 - piece.maxX }).first(where: { 0 ..< flare ~= $0 }) { all[index].right = .wall(gap) }
                else if bare.contains(where: { $0.maxX > piece.maxX && $0.minX < piece.maxX + flare }) { all[index].right = .straight }
            }
        }
        return all
    }

    /// In the coordinates the piece is in, from the bar's top edge down to the piece's lower edge.
    public static func path(_ piece: CGRect, _ sides: Sides, bar: CGRect) -> CGPath {
        let half = Half(top: bar.minY, height: piece.maxY - bar.minY, width: piece.width)
        let path = CGMutablePath()
        half.add(sides.right, to: path, x: { piece.maxX + $0 }, down: true)
        half.add(sides.left, to: path, x: { piece.minX - $0 }, down: false)
        path.closeSubpath()
        return path
    }

    /// The piece's window: up to the bar's top, and out to where its sides reach, no further. A window takes the clicks even
    /// where it is clear, and a real icon may end a point before the pill begins.
    public static func room(_ piece: CGRect, _ sides: Sides, bar: CGRect) -> CGRect {
        let height = piece.maxY - bar.minY, left = reach(sides.left, height), right = reach(sides.right, height)
        return CGRect(x: piece.minX - left, y: bar.minY, width: left + piece.width + right, height: height)
    }

    /// How far past the piece's own edge a side is drawn.
    public static func reach(_ side: Side, _ height: CGFloat) -> CGFloat {
        switch side {
        case .flare: min(flare, height / 2)
        case .straight: 0
        case let .joined(out), let .wall(out): out
        }
    }

    /// The sides to draw while the pieces `moving` are on their way to where `next` is right. Windows don't move quite
    /// alike (research 021), so nothing joins a piece that moves: where they were joined, or will be, both go straight up.
    public static func onTheWay(_ next: [Sides], of pieces: [CGRect], was: [Sides?], moving: Set<Int>) -> [Sides] {
        guard !moving.isEmpty else { return next }
        func joined(_ side: Side?) -> Bool { if case .joined = side { true } else { false } }
        var all = next
        for index in next.indices {
            if joined(was[index]?.left), !joined(next[index].left) { all[index].left = .straight }
            if joined(was[index]?.right), !joined(next[index].right) { all[index].right = .straight }
        }
        let order = pieces.indices.sorted { pieces[$0].minX < pieces[$1].minX }
        for (left, right) in zip(order, order.dropFirst()) where joined(next[left].right) && (moving.contains(left) || moving.contains(right)) {
            (all[left].right, all[right].left) = (.straight, .straight)
        }
        return all
    }

    /// One side of a piece. Both are the same drawing, the left one mirrored: `x` turns how far out a point is into where.
    private struct Half {
        var top: CGFloat, height: CGFloat, width: CGFloat

        func add(_ side: Side, to path: CGMutablePath, x: (CGFloat) -> CGFloat, down: Bool) {
            let low = top + height, corner = min(Outline.corner, width / 2, height / 2), part = corner / Outline.corner
            func at(_ out: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x(out), y: y) }
            // From the top edge to the lower one, as steps that can be gone through either way.
            var steps: [(from: CGPoint, one: CGPoint?, two: CGPoint?, to: CGPoint)] = []
            func round(from y: CGFloat) {
                steps.append((at(0, y), nil, nil, at(0, low - corner)))
                // The draft's corner is one curve with its point in the corner.
                steps.append((at(0, low - corner), at(0, low - corner / 3), at(-corner / 3, low), at(-corner, low)))
            }
            switch side {
            case .flare:
                let flare = Outline.reach(.flare, height), near = flare / 5
                steps.append((at(flare, top), at(near, top), at(0, top + near), at(0, top + flare)))
                round(from: top + flare)
            case .straight:
                round(from: top)
            case let .wall(out):
                steps.append((at(out, top), nil, nil, at(out, low)))
            case let .joined(out):
                let end = top + height * Outline.notch
                steps.append((at(out, top), nil, nil, at(out, end)))
                steps.append((at(out, end), at(-2 * part, min(end + 3, low)), at(-4 * part, low), at(-11 * part, low)))
            }
            if !down { steps = steps.reversed().map { ($0.to, $0.two, $0.one, $0.from) } }
            for step in steps {
                if path.isEmpty { path.move(to: step.from) } else { path.addLine(to: step.from) }
                if let one = step.one, let two = step.two { path.addCurve(to: step.to, control1: one, control2: two) } else { path.addLine(to: step.to) }
            }
        }
    }
}

/// Every piece on one bar with its sides, which follow from all of them together. For Liquid.
public struct BarPieces: Equatable, Sendable {
    public enum ID: Hashable, Sendable {
        case menus, desktops, lights, song, pill
        /// With its shape's `id`.
        case icons(String)
    }

    public private(set) var rects: [ID: CGRect] = [:]
    public private(set) var sides: [ID: Sides] = [:]
    private var order: [ID] = []

    /// `others`: windows that other apps float over the bar.
    public init(_ snapshot: BarSnapshot, shapes: [BarShape], cover: MenusCover?, pill: CGRect?, runs: [HiddenRun], widgets: [ID: CGRect], others: [CGRect] = []) {
        rects = widgets
        rects[.pill] = pill
        for shape in shapes where shape.role != .bar { rects[shape.role == .menus ? .menus : .icons(shape.id)] = shape.rect }
        if let island = cover?.island { rects[.menus] = island }
        order = rects.keys.sorted { rects[$0]!.minX < rects[$1]!.minX }

        let hidden = Set((Plan.statusRun(snapshot)?.items ?? []).map(\.id) + runs.flatMap { $0.items + [$0.more].compactMap { $0 } }.map(\.id))
        let icons = shapes.filter { $0.role == .items }.map(\.rect)
        let bar = snapshot.display.barRect
        let bare = snapshot.items.filter { item in
            Arrange.onBar(item, bar) && !hidden.contains(item.id) && !icons.contains { $0.minX <= item.frame.midX && item.frame.midX <= $0.maxX }
        }.map(\.frame)
        var all = Outline.sides(of: order.map { rects[$0]! }, on: snapshot.display, bare: bare + others.filter { $0.intersects(bar) })
        // The icons' piece lies behind them and takes no clicks, so it draws the whole of a gap beside it. Anything else has a
        // window, and an icon may end a point before the pill begins.
        for at in order.indices.dropLast() {
            guard case let .joined(left) = all[at].right, case let .joined(right) = all[at + 1].left else { continue }
            if case .icons = order[at] { (all[at].right, all[at + 1].left) = (.joined(left + right), .joined(0)) }
            else if case .icons = order[at + 1] { (all[at].right, all[at + 1].left) = (.joined(0), .joined(left + right)) }
        }
        // Nothing is drawn past the menus' cover, whose window ends where it must.
        if let cover, let island = cover.island, let at = order.firstIndex(of: .menus), Outline.reach(all[at].right, island.maxY - cover.rect.minY) > cover.rect.maxX - island.maxX {
            if case .joined = all[at].right { all[at + 1].left = .straight }
            all[at].right = .straight
        }
        sides = Dictionary(uniqueKeysWithValues: zip(order, all))
    }

    /// The sides to draw while some are still on their way here from how it was.
    public func sides(from was: BarPieces?, moving: Set<ID>) -> [ID: Sides] {
        let now = Outline.onTheWay(order.map { sides[$0]! }, of: order.map { rects[$0]! }, was: order.map { was?.sides[$0] },
                                   moving: Set(order.indices.filter { moving.contains(order[$0]) }))
        return Dictionary(uniqueKeysWithValues: zip(order, now))
    }
}

extension BarPieces {
    /// Where a panel pours from: a whole piece.
    public func mouth(of id: ID, start: CGFloat) -> Pour.Mouth? {
        guard let rect = rects[id], let sides = sides[id] else { return nil }
        return Pour.Mouth(span: rect.minX ... rect.maxX, left: Self.edge(sides.left), right: Self.edge(sides.right), start: start)
    }

    /// Or a part of the icons' piece, like the arrow. None where no piece lies behind them.
    public func mouth(at part: ClosedRange<CGFloat>) -> Pour.Mouth? {
        let middle = (part.lowerBound + part.upperBound) / 2
        guard let id = icons(at: middle), let all = mouth(of: id, start: middle) else { return nil }
        // Next to the piece's end it goes on from there.
        let left = part.lowerBound - all.span.lowerBound < Pour.corner, right = all.span.upperBound - part.upperBound < Pour.corner
        return Pour.Mouth(span: (left ? all.span.lowerBound : part.lowerBound) ... (right ? all.span.upperBound : part.upperBound),
                          left: left ? all.left : .inside, right: right ? all.right : .inside, start: middle)
    }

    public func icons(at x: CGFloat) -> ID? {
        rects.first { id, rect in if case .icons = id { rect.minX <= x && x <= rect.maxX } else { false } }?.key
    }

    /// Everything that runs together with it.
    public func body(of id: ID) -> Set<ID> {
        guard let at = order.firstIndex(of: id) else { return [] }
        func joined(_ side: Side?) -> Bool { if case .joined = side { true } else { false } }
        var first = at, last = at
        while first > 0, joined(sides[order[first]]?.left) { first -= 1 }
        while last < order.count - 1, joined(sides[order[last]]?.right) { last += 1 }
        return Set(order[first ... last])
    }

    private static func edge(_ side: Side) -> Pour.Edge { if case let .joined(far) = side { .joined(far) } else { .corner } }
}

/// One bar's pieces over time. Windows and what the backdrop draws don't move quite alike (research 021), so a piece that moves is
/// on its own until it is there.
public struct PieceMoves: Equatable, Sendable {
    /// How to draw the bar now.
    public struct Step: Equatable, Sendable {
        public var sides: [BarPieces.ID: Sides]
        /// Whether what has another place moves there, rather than being there at once.
        public var animated: Bool
        /// Something is there at once, in the backdrop and the covers too.
        public var still: Bool
        /// When everything has arrived, and the bar is to be drawn again. Nil when nothing set off.
        public var arrives: TimeInterval?
    }

    private var pieces: BarPieces?
    /// How it was before the first move that is still under way.
    private var was: BarPieces?
    private var moving: Set<BarPieces.ID> = []
    private var arrives: TimeInterval = 0

    public init() {}

    /// `lasting`: how long a move takes, or 0 where nothing moves.
    public mutating func go(to next: BarPieces, at now: TimeInterval, animated: Bool, lasting: TimeInterval) -> Step {
        if now >= arrives { (was, moving) = (pieces, []) }
        let shifts = next.rects.compactMap { id, rect in
            pieces?.rects[id].flatMap { $0 == rect ? nil : (id: id, far: max(abs($0.minX - rect.minX), abs($0.maxX - rect.maxX))) }
        }
        pieces = next
        // The clock gets a little wider or narrower with its digits. The real icons jump along, and so do the pieces, joined.
        let moves = animated && (shifts.isEmpty || !moving.isEmpty || shifts.contains { $0.far > 8 })
        let leaves = moves && !shifts.isEmpty && lasting > 0
        if leaves {
            moving.formUnion(shifts.map(\.id))
            arrives = now + lasting
        }
        return Step(sides: next.sides(from: was, moving: moving), animated: moves, still: !shifts.isEmpty && !moves, arrives: leaves ? arrives : nil)
    }
}
