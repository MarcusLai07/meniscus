// How the Timeline's card hangs on the ruler in Liquid (docs/THEMES.md): a drop beside it, joined to it by a neck. Pure.

import CoreGraphics

public struct Neck: Equatable, Sendable {
    /// How far from the ruler the card is.
    public static let length: CGFloat = 16
    /// How far the neck reaches into the ruler, over the line along its side.
    public static let overlap: CGFloat = 1
    /// Half of how high the neck is, and how round the card and the corner between them are.
    static let half: CGFloat = 12, corner: CGFloat = 22, fillet: CGFloat = 5
    /// How much higher it is at the ruler, on each side, where there is room.
    public static let flare: CGFloat = 22
    private static let least: CGFloat = 6, bend: CGFloat = 8

    /// How far down the card it is.
    public var at: CGFloat
    /// How much higher than `half` it is at the ruler, upwards and downwards.
    public var up: CGFloat, down: CGFloat

    public init(at: CGFloat, up: CGFloat = Neck.flare, down: CGFloat = Neck.flare) { (self.at, self.up, self.down) = (at, up, down) }

    /// A card for something at `y` on a ruler, whose ends are half circles of `round`: its upper edge, and its neck.
    public static func place(at y: CGFloat, height: CGFloat, rail: ClosedRange<CGFloat>, round: CGFloat) -> (top: CGFloat, neck: Neck) {
        // A half circle hardly bends at first, so it can begin a little way into the ends.
        let first = rail.lowerBound + round - bend, last = rail.upperBound - round + bend
        let middle = min(max(y, first + half + least), last - half - least)
        let top = min(max((middle - height / 2).rounded(), rail.lowerBound), rail.upperBound - height)
        // No further than the card itself, or its window would cut it off.
        return (top, Neck(at: middle - top, up: min(flare, middle - half - max(first, top)), down: min(flare, min(last, top + height) - half - middle)))
    }

    /// In the card's own coordinates. `leading`: the ruler is on its left.
    public func path(_ card: CGSize, leading: Bool) -> CGPath {
        let path = CGMutablePath()
        outline(card, leading, path)
        let out = side(-Self.length - Self.overlap, card, leading)
        path.addLine(to: CGPoint(x: out, y: at + Self.half + down))
        path.addLine(to: CGPoint(x: out, y: at - Self.half - up))
        path.closeSubpath()
        return path
    }

    /// Its edge, which is open at the ruler.
    public func line(_ card: CGSize, leading: Bool) -> CGPath {
        let path = CGMutablePath()
        outline(card, leading, path)
        return path
    }

    private func side(_ x: CGFloat, _ card: CGSize, _ leading: Bool) -> CGFloat { leading ? x : card.width - x }

    /// From the ruler over the neck and round the card, back to the ruler.
    private func outline(_ card: CGSize, _ leading: Bool, _ path: CGMutablePath) {
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: side(x, card, leading), y: y) }
        let upper = at - Self.half, lower = at + Self.half, far = card.width, high = card.height
        // Beside the neck there is room for a round corner, and for the one between them.
        let round = max(min(Self.corner, upper - Self.fillet, high - lower - Self.fillet), 0)
        path.move(to: point(-Self.length, upper - up))
        path.addCurve(to: point(-Self.fillet, upper), control1: point(-Self.length, upper - up * 0.3), control2: point(-Self.length * 0.55, upper))
        path.addQuadCurve(to: point(0, upper - Self.fillet), control: point(0, upper))
        path.addLine(to: point(0, round))
        path.addQuadCurve(to: point(round, 0), control: point(0, 0))
        path.addLine(to: point(far - round, 0))
        path.addQuadCurve(to: point(far, round), control: point(far, 0))
        path.addLine(to: point(far, high - round))
        path.addQuadCurve(to: point(far - round, high), control: point(far, high))
        path.addLine(to: point(round, high))
        path.addQuadCurve(to: point(0, high - round), control: point(0, high))
        path.addLine(to: point(0, lower + Self.fillet))
        path.addQuadCurve(to: point(-Self.fillet, lower), control: point(0, lower))
        path.addCurve(to: point(-Self.length, lower + down), control1: point(-Self.length * 0.55, lower), control2: point(-Self.length, lower + down * 0.3))
    }
}
