import Testing
@testable import BarModel

/// Microphones are told apart by a number: 1 the Mac's own, 2 a headset.
@Suite struct MicrophoneHoldTests {
    @Test func whatWeMutedIsUnmutedWhenWeLetGo() {
        var hold = MicrophoneHold()
        #expect(hold.muted(1) == nil)
        let last = hold.letGo()
        #expect(last == 1 && hold.device == nil)
        let none = hold.letGo()
        #expect(none == nil)
    }

    @Test func aMuteLiftedElsewhereIsNoLongerOurs() {
        var hold = MicrophoneHold()
        _ = hold.muted(1)
        // Unmuted by another app, and then a headset comes: it isn't muted unasked.
        let step = hold.look(now: 1, stillMuted: false), next = hold.look(now: 2, stillMuted: nil)
        #expect(step == .nothing && next == .nothing && hold.device == nil)
        // Nor when both are found at one look.
        _ = hold.muted(1)
        let both = hold.look(now: 2, stillMuted: false)
        #expect(both == .nothing && hold.device == nil)
    }

    @Test func anotherMicrophoneTakesTheMuteOver() {
        var hold = MicrophoneHold()
        _ = hold.muted(1)
        let same = hold.look(now: 1, stillMuted: true), moved = hold.look(now: 2, stillMuted: true)
        #expect(same == .nothing)
        #expect(moved == .move(from: 1, to: 2))
        #expect(hold.device == 2)
    }

    @Test func oneThatWasPulledOutHandsItsMuteOn() {
        var hold = MicrophoneHold()
        _ = hold.muted(2)
        // It is gone, so it can't say whether it is muted.
        let moved = hold.look(now: 1, stillMuted: nil)
        #expect(moved == .move(from: 2, to: 1) && hold.device == 1)
        let none = hold.look(now: nil, stillMuted: true)
        #expect(none == .move(from: 1, to: nil) && hold.device == nil)
    }

    @Test func aClickBeforeTheNextLookLeavesNoneBehind() {
        var hold = MicrophoneHold()
        _ = hold.muted(1)
        let left = hold.muted(2)
        #expect(left == 1 && hold.device == 2)
        let again = hold.muted(2)
        #expect(again == nil)
        let unmuted = hold.unmuted(1)
        #expect(unmuted == 2 && hold.device == nil)
        _ = hold.muted(1)
        let own = hold.unmuted(1)
        #expect(own == nil && hold.device == nil)
    }
}
