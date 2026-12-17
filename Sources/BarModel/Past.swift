// The last hours of something that is measured once a minute, as the surface of a liquid (docs/THEMES.md).

import Foundation

public struct Past: Equatable, Sendable {
    public struct Stretch: Equatable, Sendable {
        /// Both from 0 to 1: how far along, and how high.
        public var points: [CGPoint]
        /// Nobody measured the others: the Mac slept, or the app wasn't running.
        public var known: Bool

        public init(points: [CGPoint], known: Bool) { (self.points, self.known) = (points, known) }
    }

    /// Side by side from the one end to the other, each from where the last one ends. None when nothing is known at all.
    public private(set) var stretches: [Stretch] = []

    /// `columns`: how many points at most; what lies between two is evened out. `latest`: where it stands at the end.
    public init(_ all: [(time: Date, value: Double)], until now: Date, span: TimeInterval, top: Double, columns: Int, latest: Double? = nil) {
        let start = now.addingTimeInterval(-span), gap = 300.0
        func height(_ value: Double) -> Double { min(max(value / top, 0), 1) }
        let shown = all.filter { $0.time >= start && $0.time <= now }
        guard let first = shown.first, let last = shown.last else {
            if let latest { stretches = [Stretch(points: [CGPoint(x: 0, y: height(latest)), CGPoint(x: 1, y: height(latest))], known: true)] }
            return
        }
        // Runs without a gap, and in each the middle of every column.
        var runs: [[CGPoint]] = [], column = -1, before: Date?, sum = (x: 0.0, y: 0.0, count: 0.0)
        func settle() {
            if sum.count > 0 { runs[runs.count - 1].append(CGPoint(x: sum.x / sum.count, y: sum.y / sum.count)) }
            sum = (0, 0, 0)
        }
        for point in shown {
            let x = point.time.timeIntervalSince(start) / span, here = min(Int(x * Double(columns)), columns - 1)
            if before.map({ point.time.timeIntervalSince($0) > gap }) ?? true { settle(); runs.append([CGPoint(x: x, y: height(point.value))]) } else if here != column { settle() }
            sum = (sum.x + x, sum.y + height(point.value), sum.count + 1)
            (column, before) = (here, point.time)
        }
        settle()
        let end = CGPoint(x: 1, y: height(latest ?? last.value)), asleep = now.timeIntervalSince(last.time) > gap, late = first.time.timeIntervalSince(start) > gap
        if !asleep { runs[runs.count - 1].append(end) }
        func add(_ points: [CGPoint], known: Bool) {
            if points.count > 1 { stretches.append(Stretch(points: points, known: known)) }
        }
        if late { add([CGPoint(x: 0, y: runs[0][0].y), runs[0][0]], known: false) } else { runs[0].insert(CGPoint(x: 0, y: runs[0][0].y), at: 0) }
        for (index, run) in runs.enumerated() {
            if index > 0, let left = runs[index - 1].last { add([left, run[0]], known: false) }
            add(run, known: true)
        }
        if asleep, let left = runs.last?.last { add([left, end], known: false) }
    }
}
