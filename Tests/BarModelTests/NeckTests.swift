import CoreGraphics
import Testing
@testable import BarModel

/// The Timeline's card hangs on the ruler, from y 41 to 948 on the built-in display. Its ends are half circles of 29.
@Suite struct NeckTests {
    let rail: ClosedRange<CGFloat> = 41 ... 948
    /// Without a call, with one, and four events.
    let heights: [CGFloat] = [54, 96, 310]

    /// Whether a point of the screen is in the card or its neck, with the ruler's side at x 0.
    func inside(_ card: CGRect, _ neck: Neck, _ leading: Bool, _ x: CGFloat, _ y: CGFloat) -> Bool {
        neck.path(card.size, leading: leading).contains(CGPoint(x: x - card.minX, y: y - card.minY))
    }

    @Test("The neck is at the event, and the card's middle too while there is room")
    func atTheEvent() {
        for height in heights {
            let (top, neck) = Neck.place(at: 500, height: height, rail: rail, round: 29)
            #expect(top == 500 - height / 2 && neck.at == height / 2)
        }
        // The first event of the day: the card can't go higher, but the neck can.
        let (top, neck) = Neck.place(at: 90, height: 310, rail: rail, round: 29)
        #expect(top == 41 && neck.at == 49)
    }

    @Test("At the ruler's round ends it stays on the straight part, and the card beside the ruler")
    func atTheEnds() {
        for height in heights {
            for y in stride(from: CGFloat(30), through: 960, by: 5) {
                let (top, neck) = Neck.place(at: y, height: height, rail: rail, round: 29)
                #expect(top >= rail.lowerBound && top + height <= rail.upperBound)
                #expect(top + neck.at - Neck.half - neck.up >= rail.lowerBound + 29 - 8 && top + neck.at + Neck.half + neck.down <= rail.upperBound - 29 + 8, "\(y)")
                #expect(neck.up >= 6 && neck.down >= 6)
            }
        }
    }

    @Test("It is one piece from the ruler to the card, on either side, and clear above and below the neck")
    func onePiece() {
        for leading in [true, false] {
            for height in heights {
                for y: CGFloat in [40, 90, 500, 900, 950] {
                    let (top, neck) = Neck.place(at: y, height: height, rail: rail, round: 29), middle = top + neck.at
                    let drawn = neck.path(CGSize(width: 236, height: height), leading: leading).boundingBoxOfPath
                    #expect(drawn.minY >= 0 && drawn.maxY <= height, "past the card's window, \(height) high at \(y)")
                    let card = CGRect(x: leading ? Neck.length : -Neck.length - 236, y: top, width: 236, height: height)
                    func far(_ x: CGFloat) -> CGFloat { leading ? x : -x }
                    for x in stride(from: CGFloat(-0.5), through: 236, by: 1) { #expect(inside(card, neck, leading, far(x), middle), "\(x) at \(y)") }
                    // Where the neck is at its thinnest.
                    for out in [Neck.half + 2, 60] { for side in [-1, 1] as [CGFloat] { #expect(!inside(card, neck, leading, far(Neck.length - 6), middle + side * out)) } }
                    // Wider at the ruler, and nothing past its side.
                    #expect(inside(card, neck, leading, far(0.5), middle + Neck.half + 3) && !inside(card, neck, leading, far(-4), middle))
                    for corner in [CGPoint(x: 1, y: 1), CGPoint(x: 235, y: 1), CGPoint(x: 1, y: height - 1), CGPoint(x: 235, y: height - 1)] {
                        #expect(!neck.path(card.size, leading: leading).contains(corner), "a sharp corner, \(height) high")
                    }
                }
            }
        }
    }

    @Test("Its line goes round the card and is open at the ruler")
    func line() {
        let neck = Neck.place(at: 500, height: 96, rail: rail, round: 29).neck, size = CGSize(width: 236, height: 96)
        let drawn = neck.line(size, leading: true).copy(strokingWithWidth: 2, lineCap: .butt, lineJoin: .round, miterLimit: 1)
        #expect(drawn.contains(CGPoint(x: 118, y: 0)) && drawn.contains(CGPoint(x: 236, y: 48)) && drawn.contains(CGPoint(x: 118, y: 96)))
        for x in stride(from: -Neck.length - 2, to: 200, by: 1) { #expect(!drawn.contains(CGPoint(x: x, y: neck.at))) }
    }
}
