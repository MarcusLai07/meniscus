import CoreGraphics
import Testing
@testable import BarModel

private let screen = CGRect(x: 0, y: 0, width: 1200, height: 800)
private let window = CGRect(x: 100, y: 100, width: 600, height: 400)

struct WindowDraggingTests {
    @Test func onlyAPressNearTheTopCanBeATitleBar() {
        #expect(WindowDragging.startsInTitle(CGPoint(x: 300, y: 110), of: window))
        #expect(!WindowDragging.startsInTitle(CGPoint(x: 300, y: 300), of: window))
        #expect(!WindowDragging.startsInTitle(CGPoint(x: 50, y: 110), of: window))
        // A thumbnail in Stage Manager's strip.
        #expect(!WindowDragging.startsInTitle(CGPoint(x: 20, y: 110), of: CGRect(x: 4, y: 100, width: 92, height: 107)))
    }

    @Test func aWindowThatGoesWithThePointerIsDragged() {
        let now = window.offsetBy(dx: 36, dy: 12)
        #expect(WindowDragging.judge(start: window, now: now, pointer: CGSize(width: 40, height: 14)) == .window)
    }

    @Test func aSelectionAFileOrAResizeIsNot() {
        #expect(WindowDragging.judge(start: window, now: window, pointer: CGSize(width: 90, height: 0)) == .other)
        #expect(WindowDragging.judge(start: window, now: window, pointer: CGSize(width: 20, height: 0)) == .unsure)
        #expect(WindowDragging.judge(start: window, now: window, pointer: CGSize(width: 3, height: 0)) == .unsure)
        let resized = CGRect(x: 100, y: 80, width: 600, height: 420)
        #expect(WindowDragging.judge(start: window, now: resized, pointer: CGSize(width: 0, height: -20)) == .other)
    }

    @Test(arguments: [
        (CGPoint(x: 0, y: 400), WindowLayout.leftHalf), (CGPoint(x: 1199, y: 400), .rightHalf), (CGPoint(x: 600, y: 0), .fill),
        (CGPoint(x: 0, y: 10), .topLeft), (CGPoint(x: 30, y: 0), .topLeft), (CGPoint(x: 1199, y: 0), .topRight),
        (CGPoint(x: 0, y: 790), .bottomLeft), (CGPoint(x: 1180, y: 799), .bottomRight),
        (CGPoint(x: 200, y: 799), .leftThird), (CGPoint(x: 600, y: 799), .centreThird), (CGPoint(x: 1000, y: 799), .rightThird),
    ])
    func edgesAndCorners(point: CGPoint, layout: WindowLayout) {
        #expect(WindowDragging.layout(at: point, on: screen, others: []) == layout)
    }

    @Test func awayFromTheEdgesThereIsNothing() {
        #expect(WindowDragging.layout(at: CGPoint(x: 20, y: 400), on: screen, others: []) == nil)
    }

    @Test func anEdgeWithAScreenBeyondIsPassed() {
        let beside = CGRect(x: 1200, y: 0, width: 1200, height: 800)
        #expect(WindowDragging.layout(at: CGPoint(x: 1199, y: 400), on: screen, others: [beside]) == nil)
        #expect(WindowDragging.layout(at: CGPoint(x: 0, y: 400), on: screen, others: [beside]) == .leftHalf)
    }

    @Test func theFormerSizeStaysUnderThePointer() {
        let snapped = CGRect(x: 0, y: 50, width: 600, height: 700)
        let back = WindowDragging.former(CGSize(width: 300, height: 200), of: snapped, under: CGPoint(x: 450, y: 60))
        #expect(back == CGRect(x: 225, y: 50, width: 300, height: 200))
        #expect(back.contains(CGPoint(x: 450, y: 60)))
    }
}
