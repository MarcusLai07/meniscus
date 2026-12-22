import CoreGraphics
import Testing
@testable import BarModel

private func entry(_ key: Int, _ depth: Int?, away: Bool = false) -> SwitcherEntry { .init(key: key, depth: depth, isAway: away) }

struct WindowSwitcherTests {
    @Test func theFrontComesFirstThenWhatWasUsedThenFromTheFront() {
        var order = SwitcherOrder()
        order.used(3)
        order.used(4)
        let entries = [entry(1, 0), entry(2, 1), entry(3, 2), entry(4, 3), entry(5, nil)]
        #expect(order.ordered(entries, front: 1) == [1, 4, 3, 2, 5])
        #expect(order.ordered(entries, front: nil) == [4, 3, 1, 2, 5])
    }

    @Test func thoseAwayComeLast() {
        var order = SwitcherOrder()
        order.used(9)
        #expect(order.ordered([entry(9, nil, away: true), entry(1, 1), entry(2, 0)], front: nil) == [2, 1, 9])
    }

    @Test func theFirstPressGoesToTheOneBefore() {
        var pick = SwitcherPick()
        pick.list([1, 2, 3], hasFront: true)
        #expect(pick.key == 2)
        pick.step(1)
        #expect(pick.key == 3)
        pick.step(1)
        #expect(pick.key == 1)
        pick.step(-1)
        #expect(pick.key == 3)
    }

    @Test func pressesBeforeTheListAreKept() {
        var pick = SwitcherPick()
        #expect(pick.key == nil)
        pick.step(1)
        pick.list([1, 2, 3, 4], hasFront: true)
        #expect(pick.key == 3)
        // More arrive, and the choice is still the third.
        pick.list([1, 2, 3, 4, 5], hasFront: true)
        #expect(pick.key == 3)
    }

    @Test func withNothingInFrontTheFirstPressTakesTheFirst() {
        var pick = SwitcherPick()
        pick.list([1, 2], hasFront: false)
        #expect(pick.key == 1)
    }

    @Test func whatIsPointedAtStaysAsTheListGrows() {
        var pick = SwitcherPick()
        pick.list([1, 2, 3], hasFront: true)
        pick.point(at: 3)
        pick.list([7, 1, 2, 3], hasFront: true)
        #expect(pick.key == 3)
        pick.step(1)
        #expect(pick.key == 7)
    }

    @Test func rows() {
        var pick = SwitcherPick()
        pick.list([1, 2, 3, 4, 5], hasFront: false)
        pick.row(1, columns: 3)
        #expect(pick.key == 4)
        pick.row(1, columns: 3)
        #expect(pick.key == 4)
        pick.row(-1, columns: 3)
        #expect(pick.key == 1)
        // No window under the third: the last of the next row.
        pick.step(2)
        pick.row(1, columns: 3)
        #expect(pick.key == 5)
    }

    @Test func closingKeepsThePlace() {
        var pick = SwitcherPick()
        pick.list([1, 2, 3], hasFront: true)
        pick.remove([2])
        #expect(pick.key == 3)
        pick.remove([3])
        #expect(pick.key == 1)
        pick.remove([1])
        #expect(pick.key == nil)
    }

    @Test func keys() {
        #expect(SwitcherKey.read(code: 48, letter: "\t", shift: false) == .next)
        #expect(SwitcherKey.read(code: 48, letter: "\u{19}", shift: true) == .previous)
        #expect(SwitcherKey.read(code: 53, letter: nil, shift: false) == .cancel)
        #expect(SwitcherKey.read(code: 13, letter: "w", shift: false) == .close)
        // French: W is where Z is, and the key at W's place says Z.
        #expect(SwitcherKey.read(code: 6, letter: "w", shift: false) == .close)
        #expect(SwitcherKey.read(code: 13, letter: "z", shift: false) == .nothing)
        #expect(SwitcherKey.read(code: 46, letter: "ь", shift: false) == .hideApp)
        #expect(SwitcherKey.read(code: 0, letter: "a", shift: false) == .nothing)
    }

    @Test func gridAndItsRows() {
        #expect(SwitcherGrid.columns(5, width: 1400, cell: 190, gap: 8) == 5)
        #expect(SwitcherGrid.columns(30, width: 3000, cell: 190, gap: 8) == 6)
        #expect(SwitcherGrid.columns(30, width: 100, cell: 190, gap: 8) == 1)
        #expect(SwitcherGrid.shown(20, chosen: 0, columns: 6, rows: 2) == 0 ..< 12)
        #expect(SwitcherGrid.shown(20, chosen: 13, columns: 6, rows: 2) == 6 ..< 18)
        #expect(SwitcherGrid.shown(20, chosen: 19, columns: 6, rows: 2) == 12 ..< 20)
        #expect(SwitcherGrid.shown(0, chosen: 0, columns: 6, rows: 2) == 0 ..< 0)
    }

    @Test func eachWindowFindsItsEntry() {
        let one = CGRect(x: 0, y: 0, width: 800, height: 600), two = CGRect(x: 100, y: 100, width: 700, height: 500)
        let listed = [AppWindow(id: 11, title: nil, frame: one, onScreen: true), AppWindow(id: 12, title: nil, frame: two, onScreen: true),
                      AppWindow(id: 13, title: nil, frame: one, onScreen: false)]
        #expect(WindowMatch.numbers(of: [("a", two), ("b", one)], in: listed) == [12, 11])
    }

    @Test func aWindowShrunkToTheStripIsStillFoundWhenItIsTheOnlyOneLeft() {
        let one = CGRect(x: 0, y: 0, width: 800, height: 600)
        let listed = [AppWindow(id: 11, title: nil, frame: one, onScreen: true), AppWindow(id: 12, title: nil, frame: CGRect(x: 4, y: 300, width: 66, height: 82), onScreen: true)]
        #expect(WindowMatch.numbers(of: [("a", one), ("b", one.offsetBy(dx: 40, dy: 40))], in: listed) == [11, 12])
    }

    @Test func otherDesktopsAreElsewhere() {
        let desktops: [Int: Set<Int>] = [1: [10, 11], 2: [20]]
        #expect(!WindowMatch.isElsewhere(10, onScreen: [10], desktops: desktops))
        #expect(!WindowMatch.isElsewhere(11, onScreen: [10], desktops: desktops))
        #expect(WindowMatch.isElsewhere(20, onScreen: [10], desktops: desktops))
        #expect(!WindowMatch.isElsewhere(99, onScreen: [10], desktops: desktops))
    }
}
