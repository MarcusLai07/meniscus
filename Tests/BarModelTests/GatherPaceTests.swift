import CoreGraphics
import Foundation
import Testing
@testable import BarModel

/// When a hidden item may be dragged: only while nobody uses the Mac, and never many in a row.
@Suite struct GatherPaceTests {
    let here = CGPoint(x: 400, y: 300), there = CGPoint(x: 460, y: 310)

    /// Still since `at - stillFor`, and no click, scroll or key for as long.
    private func asked(_ pace: inout GatherPace, at time: TimeInterval, pointer: CGPoint? = nil, down: Bool = false, sinceInput: TimeInterval = 100) -> Bool {
        pace.isQuiet(pointer: pointer ?? here, buttonDown: down, sinceInput: sinceInput, now: time)
    }

    @Test func aMacLeftAloneIsQuiet() {
        var pace = GatherPace()
        #expect(!asked(&pace, at: 0))
        #expect(!asked(&pace, at: 1))
        #expect(asked(&pace, at: GatherPace.still))
    }

    @Test func aPointerOnTheMoveIsNot() {
        var pace = GatherPace()
        _ = asked(&pace, at: 0)
        #expect(!asked(&pace, at: 5, pointer: there))
        #expect(!asked(&pace, at: 5 + GatherPace.still - 0.1, pointer: there))
        #expect(asked(&pace, at: 5 + GatherPace.still, pointer: there))
    }

    @Test func aButtonDownOrAKeyJustPressedIsNot() {
        var pace = GatherPace()
        _ = asked(&pace, at: 0)
        #expect(!asked(&pace, at: 10, down: true))
        #expect(!asked(&pace, at: 10, sinceInput: 1))
        #expect(asked(&pace, at: 10, sinceInput: GatherPace.still))
    }

    /// Our own drag lets go of the button, which macOS counts as input: with the pointer back where we left it, the next drag
    /// follows at once.
    @Test func ourOwnDragDoesNotCountAsSomeone() {
        var pace = GatherPace()
        _ = asked(&pace, at: 0)
        #expect(asked(&pace, at: 10))
        pace.dragged(leaving: here, at: 11)
        #expect(asked(&pace, at: 11.3, sinceInput: 0.4))
    }

    /// The pointer jumped about while someone used the Mac (2026-12-21): for 1.5 s after each drag, the next one came
    /// whatever the mouse did.
    @Test func aHandOnTheMouseRightAfterADragStopsTheNext() {
        var pace = GatherPace()
        _ = asked(&pace, at: 0)
        pace.dragged(leaving: here, at: 10)
        #expect(!asked(&pace, at: 10.3, pointer: there, sinceInput: 0.4))
        #expect(!asked(&pace, at: 11, pointer: there, sinceInput: 1.1))
        #expect(asked(&pace, at: 10.3 + GatherPace.still, pointer: there, sinceInput: 10))
    }

    @Test func manyDragsInAMinuteWaitForTheMinuteToPass() {
        var pace = GatherPace()
        _ = asked(&pace, at: 0)
        var time: TimeInterval = 10
        for _ in 0 ..< GatherPace.brake {
            #expect(asked(&pace, at: time))
            pace.dragged(leaving: here, at: time)
            time += 1
        }
        #expect(!asked(&pace, at: time))
        #expect(!asked(&pace, at: 10 + GatherPace.within - 0.1))
        #expect(asked(&pace, at: 10 + GatherPace.within))
    }
}
