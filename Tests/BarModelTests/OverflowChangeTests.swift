import Foundation
import Testing
@testable import BarModel

/// A made-up overflow, which each press opens or closes after a tenth of a second.
private struct Bar {
    var isOpen: Bool
    var presses = 0
    /// Presses that do nothing, and times at which somebody else presses.
    var lost = 0
    var others: [TimeInterval] = []
    private var due: [TimeInterval] = []

    init(open: Bool, lost: Int = 0, others: [TimeInterval] = []) { (isOpen, self.lost, self.others) = (open, lost, others) }

    /// Runs a change to its end, and says whether it got there and when.
    mutating func run(open: Bool) -> (right: Bool, time: TimeInterval) {
        var change = OverflowChange(open: open, at: 0), time = 0.0
        while true {
            for press in (due + others).filter({ $0 <= time }) {
                isOpen.toggle()
                due.removeAll { $0 == press }
                others.removeAll { $0 == press }
            }
            switch change.step(isOpen: isOpen, at: time) {
            case let .done(right): return (right, time)
            case .wait: break
            case .press:
                presses += 1
                if presses > lost { due.append(time + 0.1) }
            }
            time += 0.04
        }
    }
}

@Suite struct OverflowChangeTests {
    @Test func opensAndClosesWithOnePress() {
        var bar = Bar(open: false)
        #expect(bar.run(open: true).right)
        #expect(bar.isOpen && bar.presses == 1)
        #expect(bar.run(open: false).right)
        #expect(!bar.isOpen && bar.presses == 2)
    }

    /// A press on one that is closed already would open it.
    @Test func leavesAClosedOneAlone() {
        var bar = Bar(open: false)
        #expect(bar.run(open: false).right)
        #expect(!bar.isOpen && bar.presses == 0)
    }

    @Test func pressesAgainWhenAPressIsLost() {
        var bar = Bar(open: true, lost: 2)
        let end = bar.run(open: false)
        #expect(end.right && !bar.isOpen && bar.presses == 3)
        #expect(end.time < 3)
    }

    /// The reveal bar closed right after its « was pressed: that press still opens it.
    @Test func closesOneThatIsStillOpening() {
        var bar = Bar(open: false, others: [0.2])
        #expect(bar.run(open: false).right)
        #expect(!bar.isOpen && bar.presses == 1)
    }

    /// Somebody else's press in the same moment undoes ours.
    @Test func closesAgainAfterAnothersPress() {
        var bar = Bar(open: true, others: [0.04])
        #expect(bar.run(open: false).right)
        #expect(!bar.isOpen)
    }

    @Test func givesUpOnOneThatWillNotClose() {
        var bar = Bar(open: true, lost: .max)
        let end = bar.run(open: false)
        #expect(!end.right && end.time < 7 && bar.presses < 9)
    }

    /// macOS may have put another arrow in its place, and silence is not "closed".
    @Test func waitsForOneThatDoesNotSay() {
        var change = OverflowChange(open: false, at: 0)
        #expect(change.step(isOpen: nil, at: 0) == .wait)
        #expect(change.step(isOpen: nil, at: 2) == .wait)
        #expect(change.step(isOpen: true, at: 2.1) == .press)
        #expect(change.step(isOpen: false, at: 2.2) == .wait)
        #expect(change.step(isOpen: nil, at: 2.4) == .wait)
        #expect(change.step(isOpen: false, at: 2.5) == .wait)
        #expect(change.step(isOpen: false, at: 3) == .done(true))
    }

    @Test func theArrowIsKnownByItsOwner() {
        let arrow = { Identity.kind(of: ItemID(owner: "com.apple.MenuBarAgent", key: "menu-bar-overflow-indicator" + $0)) }
        #expect(arrow("") == .overflow(expanded: false))
        #expect(arrow("-expanded") == .overflow(expanded: true))
    }
}
