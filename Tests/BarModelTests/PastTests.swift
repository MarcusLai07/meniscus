import BarModel
import Foundation
import Testing

@Suite("The last hours, as liquid")
struct PastTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func minutes(_ range: ClosedRange<Int>, _ value: (Int) -> Double) -> [(time: Date, value: Double)] {
        range.map { (now.addingTimeInterval(Double(-$0) * 60), value($0)) }.reversed()
    }

    private func past(_ points: [(time: Date, value: Double)], latest: Double? = nil) -> Past {
        Past(points, until: now, span: 6 * 3600, top: 100, columns: 36, latest: latest)
    }

    @Test("Without a history it stands level")
    func level() {
        let past = past([], latest: 80)
        #expect(past.stretches == [.init(points: [CGPoint(x: 0, y: 0.8), CGPoint(x: 1, y: 0.8)], known: true)])
        #expect(self.past([]).stretches.isEmpty)
    }

    @Test("It reaches from one side to the other, without a hole or a step between its stretches")
    func whole() throws {
        for points in [minutes(0 ... 400) { Double($0) / 5 }, minutes(0 ... 60) { _ in 50 }, minutes(200 ... 350) { _ in 50 }, minutes(0 ... 30) { _ in 30 }, minutes(3 ... 3) { _ in 60 }] {
            let all = past(points, latest: 40).stretches
            #expect(try #require(all.first?.points.first).x == 0)
            #expect(try #require(all.last?.points.last) == CGPoint(x: 1, y: 0.4))
            for (one, next) in zip(all, all.dropFirst()) { #expect(one.points.last == next.points.first) }
            for stretch in all {
                #expect(stretch.points.count > 1)
                #expect(zip(stretch.points, stretch.points.dropFirst()).allSatisfy { $0.x <= $1.x })
            }
        }
    }

    @Test("What nobody measured is a stretch of its own")
    func gaps() {
        // Asleep from five hours ago until an hour ago.
        let slept = past(minutes(300 ... 360) { _ in 90 } + minutes(0 ... 60) { _ in 70 }, latest: 70)
        #expect(slept.stretches.map(\.known) == [true, false, true])
        // Running for an hour, and nothing from before.
        let new = past(minutes(0 ... 60) { _ in 70 }, latest: 70)
        #expect(new.stretches.map(\.known) == [false, true])
        #expect(new.stretches.first?.points.allSatisfy { $0.y == 0.7 } == true)
        // Four minutes are no gap.
        #expect(past(minutes(10 ... 360) { _ in 70 } + minutes(0 ... 6) { _ in 70 }, latest: 70).stretches.map(\.known) == [true])
    }

    @Test("It stays in its vessel")
    func inside() {
        let past = past(minutes(0 ... 360) { $0 == 100 ? 130 : 60 }, latest: 200)
        #expect(past.stretches.flatMap(\.points).allSatisfy { (0 ... 1).contains($0.y) && (0 ... 1).contains($0.x) })
    }
}
