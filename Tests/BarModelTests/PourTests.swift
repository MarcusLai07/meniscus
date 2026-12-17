import CoreGraphics
import Testing
@testable import BarModel

/// How a panel pours out of the bar, with the built-in display's sizes: the pill at 1246 to 1456, the arrow's piece from 1049.
@Suite struct PourTests {
    let pill = Pour.Mouth(span: 1246 ... 1456, left: .inside, right: .corner, start: 1391)
    let arrow = Pour.Mouth(span: 1049 ... 1072, left: .corner, right: .inside, start: 1060)
    var clock: Pour { Pour(mouth: pill, into: CGRect(x: 1136, y: 39, width: 320, height: 658), foot: 30, top: 0) }
    var tray: Pour { Pour(mouth: arrow, into: CGRect(x: 901, y: 39, width: 318, height: 47), foot: 30, top: 0) }
    /// On the external display the panel can't go further right than 6 points from its end, so it ends before the pill does.
    var clamped: Pour { Pour(mouth: .init(span: 1696 ... 1916, left: .corner, right: .corner, start: 1800), into: CGRect(x: 1594, y: 36, width: 320, height: 658), foot: 27, top: 0) }
    /// No wider than what it pours from.
    var narrow: Pour { Pour(mouth: pill, into: CGRect(x: 1246, y: 39, width: 210, height: 300), foot: 30, top: 0) }
    var poured: [Pour] { [clock, tray, clamped, narrow] }
    let tenths = stride(from: CGFloat(0.1), through: 1, by: 0.1)

    @Test func nothingIsOutAtFirst() {
        for pour in poured { #expect(pour.path(0).boundingBoxOfPath.maxY <= pour.foot + 0.01) }
        #expect(Pour(mouth: nil, into: tray.into, foot: 30, top: 0).path(0).boundingBoxOfPath.height < 0.01)
    }

    @Test func inTheEndItIsThePanelOnItsNeck() {
        for pour in poured {
            let path = pour.path(1), into = pour.into, box = path.boundingBoxOfPath
            #expect(path.contains(CGPoint(x: into.midX, y: into.midY)))
            // Out of the middle of a straight edge its neck is wider at the top than a narrow panel.
            let left = pour.mouth!.left == .inside ? min(into.minX, pour.mouth!.span.lowerBound - 11) : into.minX
            #expect(abs(box.maxY - into.maxY) < 0.01 && abs(box.minX - left) < 0.01)
            for x in [into.minX + 2, into.maxX - 2] { #expect(!path.contains(CGPoint(x: x, y: into.maxY - 2)), "a lower corner isn't round") }
            for y in stride(from: pour.foot, to: into.minY, by: 1) { #expect(path.contains(CGPoint(x: pour.mouth!.start, y: y))) }
        }
    }

    /// Real icons are there, and have to be seen and clicked.
    @Test func aboveThePanelItStaysUnderItsMouth() {
        for pour in poured {
            let span = pour.mouth!.span
            for by in tenths {
                let path = pour.path(by)
                for x in stride(from: pour.into.minX - 4, to: pour.into.maxX + 4, by: 2) where x < span.lowerBound - 13 || x > span.upperBound + 13 {
                    for y in stride(from: 1, to: pour.into.minY - 2, by: 2) { #expect(!path.contains(CGPoint(x: x, y: y)), "\(x), \(y) at \(by)") }
                }
            }
        }
    }

    @Test func itIsWholeAllTheWay() {
        for pour in poured {
            var last: CGFloat = 0
            for by in tenths {
                let path = pour.path(by), bottom = path.boundingBoxOfPath.maxY
                #expect(bottom > last)
                last = bottom
                for y in stride(from: pour.foot - 1, to: bottom - 1, by: 1) { #expect(path.contains(CGPoint(x: pour.mouth!.start, y: y)), "\(y) at \(by)") }
            }
        }
    }

    @Test func itsFarEdgeSwingsALittle() {
        for pour in poured {
            let swung = pour.path(1.1).boundingBoxOfPath
            #expect(swung.maxY > pour.into.maxY && swung.maxY <= pour.into.maxY + Pour.swing)
            #expect(pour.window.contains(swung))
            for by in tenths { #expect(pour.window.contains(pour.path(by).boundingBoxOfPath)) }
        }
    }

    @Test func withoutAMouthItIsADropOfItsOwn() {
        for pour in [Pour(mouth: nil, into: tray.into, foot: 30, top: 0).path(1), tray.path(1, loose: 1), clock.path(1, loose: 1)] {
            #expect(pour.boundingBoxOfPath.minY >= 39 - 0.01)
        }
        let path = Pour(mouth: nil, into: tray.into, foot: 30, top: 0).path(1)
        for x in [tray.into.minX + 2, tray.into.maxX - 2] { for y: CGFloat in [41, 84] { #expect(!path.contains(CGPoint(x: x, y: y))) } }
        #expect(path.contains(CGPoint(x: 1060, y: 40)))
    }

    /// The line around it goes on from the piece's own, and doesn't cross the neck.
    @Test func itsLineIsOpenAtThePiece() {
        for pour in poured {
            var starts: [CGPoint] = [], closes = 0
            pour.line(1).applyWithBlock { element in
                if element.pointee.type == .moveToPoint { starts.append(element.pointee.points[0]) }
                if element.pointee.type == .closeSubpath { closes += 1 }
            }
            #expect(starts.count == 1 && closes == 0)
            for loose: CGFloat in [0, 0.5] {
                let drawn = pour.line(1, loose: loose).copy(strokingWithWidth: 2, lineCap: .butt, lineJoin: .round, miterLimit: 1)
                for y in stride(from: pour.top, to: pour.into.midY, by: 0.5) { #expect(!drawn.contains(CGPoint(x: pour.mouth!.start, y: y)), "a line across the neck at \(y)") }
            }
        }
    }

    @Test("Letting go, it stays one piece and leaves the bar from the top down")
    func lettingGo() {
        for pour in poured {
            var last = pour.path(1).boundingBoxOfPath.minY
            for loose: CGFloat in [0.25, 0.5, 0.75, 1] {
                let path = pour.path(1, loose: loose), box = path.boundingBoxOfPath
                #expect(box.minY > last + 1 && pour.window.contains(box), "\(box) at \(loose)")
                last = box.minY
                for y in stride(from: pour.into.minY + 1, to: pour.into.maxY, by: 4) { #expect(path.contains(CGPoint(x: pour.into.midX, y: y))) }
            }
            #expect(abs(last - pour.into.minY) < 0.01)
        }
    }

    @Test("A small one is round below all the way down")
    func small() {
        let one = Pour(mouth: arrow, into: CGRect(x: 1027, y: 39, width: 66, height: 47), foot: 30, top: 0)
        for by in stride(from: CGFloat(0.15), through: 1, by: 0.05) {
            let path = one.path(by), box = path.boundingBoxOfPath
            for x in [box.minX + 0.7, box.maxX - 0.7] { #expect(!path.contains(CGPoint(x: x, y: box.maxY - 0.7)), "a sharp corner at \(by)") }
        }
    }

    @Test("On its own it has an edge all the way round, from the start")
    func ownEdge() {
        let into = CGRect(x: 100, y: 39, width: 300, height: 47), drop = Pour(mouth: nil, into: into, foot: 30, top: 0)
        for by in [0.3, 1, 1.04] {
            let edge = drop.line(by).copy(strokingWithWidth: 1, lineCap: .butt, lineJoin: .round, miterLimit: 1)
            #expect(edge.contains(CGPoint(x: into.midX, y: into.minY)))
        }
        #expect(drop.path(1).boundingBoxOfPath.insetBy(dx: -0.01, dy: -0.01).contains(into))
    }
}

@Suite struct MouthTests {
    let display = DisplayInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1470, height: 956), barHeight: 33, notch: 645.5 ... 824.5)

    func pieces(icons: CGRect?) -> BarPieces {
        BarPieces(BarSnapshot(display: display, focused: true, items: [], menus: nil), shapes: icons.map { [BarShape(id: "items-0", role: .items, rect: $0)] } ?? [], cover: nil,
                  pill: CGRect(x: 1246, y: 3, width: 210, height: 27), runs: [], widgets: [.song: CGRect(x: 882, y: 3, width: 100, height: 27)])
    }

    @Test func thePillPoursAsWideAsItIs() {
        #expect(pieces(icons: CGRect(x: 1049, y: 3, width: 193, height: 27)).mouth(of: .pill, start: 1391) == .init(span: 1246 ... 1456, left: .inside, right: .corner, start: 1391))
        #expect(pieces(icons: nil).mouth(of: .pill, start: 1391)?.left == .corner)
    }

    @Test func theArrowPoursAsWideAsItself() {
        let all = pieces(icons: CGRect(x: 1049, y: 3, width: 193, height: 27))
        #expect(all.mouth(at: 1053 ... 1071) == .init(span: 1049 ... 1071, left: .corner, right: .inside, start: 1062))
        // At the other end of its piece, where that runs on into the pill.
        #expect(all.mouth(at: 1222 ... 1240) == .init(span: 1222 ... 1242, left: .inside, right: .inside, start: 1231))
        // macOS has filled the bar, and nothing lies behind the icons.
        #expect(pieces(icons: nil).mouth(at: 1053 ... 1071) == nil)
    }

    /// The icons' piece and the pill are one body of liquid; a song far from them isn't in it.
    @Test func whatRunsTogetherIsOneBody() {
        let icons = BarPieces.ID.icons("items-0")
        #expect(pieces(icons: CGRect(x: 1049, y: 3, width: 193, height: 27)).body(of: .pill) == [.pill, icons])
        #expect(pieces(icons: CGRect(x: 1049, y: 3, width: 120, height: 27)).body(of: .pill) == [.pill])
        #expect(pieces(icons: CGRect(x: 990, y: 3, width: 252, height: 27)).body(of: icons) == [.pill, icons, .song])
    }
}
