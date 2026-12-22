import CoreGraphics
import Testing
@testable import BarModel

private let area = CGRect(x: 0, y: 30, width: 1200, height: 800)

struct WindowLayoutsTests {
    @Test func theCardHasNine() {
        #expect(WindowLayout.card.count == 9)
        #expect(Set(WindowLayout.card).count == 9)
    }

    @Test func halvesLeaveTheGapAroundAndBetween() {
        let left = WindowLayout.leftHalf.frame(in: area, gap: 8), right = WindowLayout.rightHalf.frame(in: area, gap: 8)
        #expect(left == CGRect(x: 8, y: 38, width: 588, height: 784))
        #expect(right == CGRect(x: 604, y: 38, width: 588, height: 784))
        #expect(right.minX - left.maxX == 8)
    }

    @Test func withNoGapTheyTouchAndFillTheArea() {
        #expect(WindowLayout.fill.frame(in: area, gap: 0) == area)
        let thirds = [WindowLayout.leftThird, .centreThird, .rightThird].map { $0.frame(in: area, gap: 0) }
        #expect(thirds[0].maxX == thirds[1].minX && thirds[1].maxX == thirds[2].minX)
        #expect(thirds[0].minX == 0 && thirds[2].maxX == 1200)
    }

    @Test func twoThirdsAndALastThirdMeet() {
        let two = WindowLayout.twoThirds.frame(in: area, gap: 16), last = WindowLayout.rightThird.frame(in: area, gap: 16)
        #expect(last.minX - two.maxX == 16)
    }

    @Test func everyLayoutStaysInTheArea() {
        let odd = CGRect(x: -1011, y: 25, width: 1011, height: 603)
        for layout in WindowLayout.allCases {
            #expect(odd.contains(layout.frame(in: odd, gap: 16)), "\(layout)")
        }
    }

    @Test func middleIsInTheMiddle() {
        let middle = WindowLayout.middle.frame(in: area, gap: 0)
        #expect(abs(middle.midX - area.midX) <= 1 && abs(middle.midY - area.midY) <= 1)
    }

    @Test func freeAreaEndsAboveOurDockAndUnderOurBar() {
        let visible = CGRect(x: 0, y: 25, width: 1000, height: 775)
        #expect(WindowRoom.free(visible: visible, barBottom: nil, dockTop: nil) == visible)
        #expect(WindowRoom.free(visible: visible, barBottom: 33, dockTop: 700) == CGRect(x: 0, y: 33, width: 1000, height: 659))
        // A dock below what macOS leaves takes nothing more.
        #expect(WindowRoom.free(visible: visible, barBottom: 20, dockTop: 900) == visible)
    }

    @Test func aWindowIsOnTheScreenThatHasMostOfIt() {
        let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 0, width: 1000, height: 800)]
        #expect(WindowRoom.screen(of: CGRect(x: 900, y: 0, width: 400, height: 300), among: screens) == 1)
        #expect(WindowRoom.screen(of: CGRect(x: 2500, y: 0, width: 100, height: 100), among: screens) == 1)
        #expect(WindowRoom.screen(of: .zero, among: []) == nil)
    }

    @Test func aWindowThatStaysLargeIsKeptOnTheScreen() {
        let asked = WindowLayout.rightThird.frame(in: area, gap: 8)
        let at = WindowRoom.kept(CGSize(width: 700, height: 400), asked: asked, in: area, gap: 8)
        #expect(at == CGPoint(x: 492, y: 38))
        #expect(WindowRoom.kept(CGSize(width: 2000, height: 2000), asked: asked, in: area, gap: 8) == CGPoint(x: 0, y: 30))
    }

    @Test func theSameAgainPutsItBack() {
        var snaps = WindowSnaps<Int>()
        let was = CGRect(x: 100, y: 100, width: 500, height: 400), left = CGRect(x: 8, y: 38, width: 588, height: 784)
        #expect(snaps.plan(1, .leftHalf, at: was) == .to(before: was))
        snaps.record(1, .leftHalf, before: was, after: left)
        #expect(snaps.plan(1, .leftHalf, at: left) == .back(was))
        // Another one: it still goes back to where it was at first.
        #expect(snaps.plan(1, .fill, at: left) == .to(before: was))
        // Moved by hand since.
        let moved = left.offsetBy(dx: 50, dy: 0)
        #expect(snaps.plan(1, .leftHalf, at: moved) == .to(before: moved))
        #expect(snaps.snap(1, at: left)?.before == was)
        #expect(snaps.snap(1, at: moved) == nil)
        snaps.forget(1)
        #expect(snaps.plan(1, .leftHalf, at: left) == .to(before: left))
    }

    @Test func onlySoMuchIsRemembered() {
        var snaps = WindowSnaps<Int>(most: 2)
        for id in 1 ... 3 { snaps.record(id, .fill, before: .zero, after: area) }
        #expect(snaps.snap(1, at: area) == nil && snaps.snap(3, at: area) != nil)
    }
}
