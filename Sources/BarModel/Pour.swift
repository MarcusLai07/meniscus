// How a panel pours out of the bar in Liquid (docs/THEMES.md): a drop starts under the piece it belongs to, widens into a neck,
// and fills the panel's place. One outline for all of it, drawn in the panel's window behind the pill (research 021). Pure.

import CoreGraphics

public struct Pour: Equatable, Sendable {
    /// How a side of the neck begins at the piece.
    public enum Edge: Equatable, Sendable {
        /// Somewhere along the piece's lower edge.
        case inside
        /// At the piece's own end, whose side it goes on from.
        case corner
        /// At the notch beside a neighbour, so far out.
        case joined(CGFloat)
    }

    public struct Mouth: Equatable, Sendable {
        public var span: ClosedRange<CGFloat>
        public var left: Edge, right: Edge
        /// Where the drop appears.
        public var start: CGFloat

        public init(span: ClosedRange<CGFloat>, left: Edge, right: Edge, start: CGFloat) {
            (self.span, self.left, self.right, self.start) = (span, left, right, start)
        }
    }

    /// The furthest it swings past its end.
    public static let swing: CGFloat = 12
    /// How round a piece's lower corners are, where the neck takes over.
    public static let corner = Outline.corner
    static let shoulder: CGFloat = 26, round: CGFloat = 30

    /// None for a drop of its own.
    public var mouth: Mouth?
    /// The panel.
    public var into: CGRect
    /// The piece's lower edge, and the bar's top.
    public var foot: CGFloat, top: CGFloat

    public init(mouth: Mouth?, into: CGRect, foot: CGFloat, top: CGFloat) { (self.mouth, self.into, self.foot, self.top) = (mouth, into, foot, top) }

    /// With its place in another window.
    public func offsetBy(dx: CGFloat, dy: CGFloat) -> Pour {
        let moved = mouth.map { Mouth(span: $0.span.lowerBound + dx ... $0.span.upperBound + dx, left: $0.left, right: $0.right, start: $0.start + dx) }
        return Pour(mouth: moved, into: into.offsetBy(dx: dx, dy: dy), foot: foot + dy, top: top + dy)
    }

    /// Room for all of it, also while it swings.
    public var window: CGRect {
        let left = min(into.minX, mouth?.span.lowerBound ?? into.minX) - 14, right = max(into.maxX, mouth?.span.upperBound ?? into.maxX) + 14
        return CGRect(x: left, y: top, width: right - left, height: into.maxY + Self.swing + 2 - top)
    }

    /// `by`: how far it has come, 0 to 1, and a little past that as it swings. `loose`: how far it has let go of the bar and closed
    /// over, 0 to 1.
    public func path(_ by: CGFloat, loose: CGFloat = 0) -> CGPath {
        let (left, right, bottom) = sides(by, loose), path = CGMutablePath()
        outline(left, right, bottom, path)
        // Back along the piece, a little into it, so that no seam shows.
        path.addLine(to: right.back[0])
        path.addQuadCurve(to: right.back[2], control: right.back[1])
        path.addLine(to: left.back[2])
        path.addQuadCurve(to: left.back[0], control: left.back[1])
        path.closeSubpath()
        return path
    }

    /// Its edge, which is open where the piece's own goes on.
    public func line(_ by: CGFloat, loose: CGFloat = 0) -> CGPath {
        let (left, right, bottom) = sides(by, loose), path = CGMutablePath()
        outline(left, right, bottom, path)
        if loose >= 1 || mouth == nil { path.addLine(to: left.neck[0]) }
        return path
    }

    // MARK: One side

    private struct Flank {
        /// From the piece down: where it starts, then two curves, over the waist to where the panel's upper edge begins.
        var neck: [CGPoint]
        /// The panel's upper corner.
        var shoulder: [CGPoint]
        /// Just inside the piece, from where the neck starts round the piece's lower corner to its lower edge.
        var back: [CGPoint]
    }

    private func outline(_ left: Flank, _ right: Flank, _ bottom: CGFloat, _ path: CGMutablePath) {
        let l = left.shoulder[2], r = right.shoulder[2], round = max(min(Self.round, bottom - l.y, bottom - r.y, (r.x - l.x) / 2), 0)
        path.move(to: left.neck[0])
        path.addCurve(to: left.neck[3], control1: left.neck[1], control2: left.neck[2])
        path.addCurve(to: left.neck[6], control1: left.neck[4], control2: left.neck[5])
        path.addLine(to: left.shoulder[0])
        path.addQuadCurve(to: l, control: left.shoulder[1])
        path.addLine(to: CGPoint(x: l.x, y: bottom - round))
        path.addQuadCurve(to: CGPoint(x: l.x + round, y: bottom), control: CGPoint(x: l.x, y: bottom))
        path.addLine(to: CGPoint(x: r.x - round, y: bottom))
        path.addQuadCurve(to: CGPoint(x: r.x, y: bottom - round), control: CGPoint(x: r.x, y: bottom))
        path.addLine(to: r)
        path.addQuadCurve(to: right.shoulder[0], control: right.shoulder[1])
        path.addLine(to: right.neck[6])
        path.addCurve(to: right.neck[3], control1: right.neck[5], control2: right.neck[4])
        path.addCurve(to: right.neck[0], control1: right.neck[2], control2: right.neck[1])
    }

    private func sides(_ by: CGFloat, _ loose: CGFloat) -> (left: Flank, right: Flank, bottom: CGFloat) {
        let by = max(by, 0), t = min(by, 1), loose = mouth == nil ? 1 : min(max(loose, 0), 1)
        let mouth = mouth ?? Mouth(span: into.midX - 20 ... into.midX + 20, left: .inside, right: .inside, start: into.midX)
        let swing = min((by - t) * into.height, Self.swing)
        let bottom = Self.mix(foot, into.minY, loose) + (into.maxY - Self.mix(foot, into.minY, loose)) * t + swing
        return (flank(-1, mouth, t, loose, bottom), flank(1, mouth, t, loose, bottom), bottom)
    }

    /// `out`: which way is out, -1 to the left and 1 to the right.
    private func flank(_ out: CGFloat, _ mouth: Mouth, _ t: CGFloat, _ loose: CGFloat, _ bottom: CGFloat) -> Flank {
        let edge = out < 0 ? mouth.span.lowerBound : mouth.span.upperBound, end = out < 0 ? into.minX : into.maxX, kind = out < 0 ? mouth.left : mouth.right
        // It grows sideways first, or it would fall as a thread.
        let widens = min(t / 0.6, 1), neck = widens * widens * (3 - 2 * widens), body = 1 - (1 - t) * (1 - t)
        // Where the drop appears: in the flat part of the piece's edge.
        let room = (mouth.span.upperBound - mouth.span.lowerBound) / 2, half = min(10, max(room - Self.corner, 2))
        let middle = min(max(mouth.start, mouth.span.lowerBound + min(Self.corner + half, room)), mouth.span.upperBound - min(Self.corner + half, room))
        let x = Self.mix(middle + out * half, edge, neck)
        /// A panel that ends about where the piece does gets a waist instead of a shoulder.
        let wide = out * (end - edge) >= 24
        var side = Self.mix(middle + out * half, end, body)
        if wide { side = out * max(out * side, out * x) }

        let notch = top + (foot - top) * Outline.notch
        // Outwards from the neck's side, and down.
        var ends: [(CGFloat, CGFloat)] = switch kind {
        case .inside: [(11, foot), (4, foot), (0, foot + 2), (0, foot + 5)]
        case .corner: [(0, foot - Self.corner), (0, foot - 8), (0, foot - 4), (0, foot - 2)]
        case let .joined(far): [(far, notch), (far - 3, notch + 1), (-5, notch + 4), (-5, foot + 1)]
        }
        if !wide, kind != .inside { ends.replaceSubrange(2 ..< 4, with: [(-8, foot + 2), (-8, foot + 10)]) }
        if !wide, kind == .corner { ends[1] = (0, foot + 1) }
        let waist = ends[3]
        if wide {
            ends += [(waist.0, waist.1 + (into.minY - waist.1) * 0.6), (waist.0 + 5, into.minY), (12, into.minY)]
        } else {
            ends += [(waist.0, foot + 18), (out * (end - edge), foot + 20), (out * (end - edge), foot + 32)]
        }
        let starts: [(CGFloat, CGFloat)] = [(8, foot), (3, foot)] + Array(repeating: (0, foot), count: 5)
        var points = zip(starts, ends).map { CGPoint(x: x + out * Self.mix($0.0, $1.0, neck), y: min(Self.mix($0.1, $1.1, neck), bottom)) }
        // The panel's upper edge is in its place from the start, as real icons are above it.
        if wide { for index in 5 ... 6 { points[index].y = min(into.minY, bottom) } } else {
            // It leaves room below for a round corner.
            for index in 4 ... 6 { points[index].y = min(points[index].y, foot + (bottom - foot) * 0.6) }
            points[5].x = side
            points[6].x = side
        }

        let gap = wide ? out * (side - x) : 0
        points[6].x = wide ? x + out * min(12 * neck, gap / 2) : side
        let shoulder = wide ? max(min(Self.shoulder, out * (side - points[6].x), (bottom - points[6].y) / 2), 0) : 0
        var corner = [CGPoint(x: side - out * shoulder, y: points[6].y), CGPoint(x: side, y: points[6].y), CGPoint(x: side, y: points[6].y + shoulder)]
        var back = kind == .inside
            ? Array(repeating: CGPoint(x: points[0].x, y: foot - 2), count: 3)
            : [CGPoint(x: x - out * 1.5 * neck, y: points[0].y), CGPoint(x: x - out * 1.5 * neck, y: foot - 2), CGPoint(x: x - out * Self.corner * neck, y: foot - 2)]

        if loose > 0 {
            // The neck sinks back, and the panel's upper edge lies level.
            let round = max(min(Self.shoulder, (bottom - into.minY) / 2, abs(side - middle)), 0), flat = CGPoint(x: side - out * round, y: into.minY)
            points = points.map { Self.mix($0, flat, loose) }
            back = back.map { Self.mix($0, flat, loose) }
            corner = zip(corner, [flat, CGPoint(x: side, y: into.minY), CGPoint(x: side, y: into.minY + round)]).map { Self.mix($0, $1, loose) }
        }
        return Flank(neck: points, shoulder: corner, back: back)
    }

    private static func mix(_ from: CGFloat, _ to: CGFloat, _ part: CGFloat) -> CGFloat { from + (to - from) * part }
    private static func mix(_ from: CGPoint, _ to: CGPoint, _ part: CGFloat) -> CGPoint { CGPoint(x: mix(from.x, to.x, part), y: mix(from.y, to.y, part)) }
}
