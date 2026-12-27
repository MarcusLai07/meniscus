import BarModel
import Foundation
import Testing

@Suite("Refused by apps although we're allowed")
struct RefusalTests {
    /// What comes of these answers, one after the other.
    private func said(_ answers: [Bool?], to refusal: inout Refusal) -> [Bool] { answers.map { refusal.answered($0) } }

    @Test("With nobody refusing there is nothing to ask")
    func quiet() {
        var refusal = Refusal()
        #expect(refusal.pause == nil)
        refusal.refused(by: [])
        #expect(refusal.pause == nil)
    }

    @Test("Two yeses in a row start us anew, since a bad spell has gaps")
    func twice() {
        var refusal = Refusal()
        refusal.refused(by: [7, 8])
        #expect(refusal.by == [7, 8])
        let anew = said([true, false, true, true], to: &refusal)
        #expect(anew == [false, false, false, true])
    }

    @Test("An ask that failed counts as no")
    func failed() {
        var refusal = Refusal()
        refusal.refused(by: [7])
        let anew = said([true, nil, true], to: &refusal)
        #expect(anew == [false, false, false])
    }

    @Test("Another app that refuses begins the count again")
    func another() {
        var refusal = Refusal()
        refusal.refused(by: [7])
        _ = refusal.answered(true)
        refusal.refused(by: [7])
        refusal.refused(by: [9])
        let anew = said([true, true], to: &refusal)
        #expect(anew == [false, true])
    }

    @Test("It asks every few seconds for the first minute, then once a minute")
    func slower() {
        var refusal = Refusal()
        refusal.refused(by: [7])
        var pauses: [Double] = []
        for _ in 0 ..< 14 {
            pauses.append(refusal.pause ?? 0)
            _ = refusal.answered(false)
        }
        #expect(pauses == Array(repeating: 5, count: 12) + [60, 60])
    }

    @Test("One that quit or answers after all no longer counts, and with the last one it's over")
    func gone() {
        var refusal = Refusal()
        refusal.refused(by: [7, 8])
        _ = refusal.answered(true)
        refusal.refused(by: [8])
        #expect(refusal.by == [8])
        // Nobody new refused, so the count goes on.
        let on = refusal.answered(true)
        #expect(on)
        refusal.refused(by: [])
        #expect(refusal.pause == nil)
        let anew = said([true, true], to: &refusal)
        #expect(anew == [false, false])
    }

    @Test("Without the permission at all there is no app to name, and it's asked all the same")
    func untrusted() {
        var refusal = Refusal(untrusted: true)
        #expect(refusal.pause == 5)
        let anew = said([true, true], to: &refusal)
        #expect(anew == [false, true])
    }

    @Test("What the second process found: an app that refuses everybody doesn't stand in the way of the others")
    func found() {
        #expect(Refusal.allows(answering: 37, refusing: 0) == true)
        #expect(Refusal.allows(answering: 36, refusing: 1) == true)
        #expect(Refusal.allows(answering: 1, refusing: 1) == true)
        // Alone, starting anew would change nothing.
        #expect(Refusal.allows(answering: 0, refusing: 1) == false)
        // Some get through in the middle of a bad spell.
        #expect(Refusal.allows(answering: 1, refusing: 36) == false)
        // They have quit, or were too slow to say.
        #expect(Refusal.allows(answering: 0, refusing: 0) == nil)
    }

    @Test("At most three times an hour, whatever else goes wrong")
    func limit() {
        let now = Date(timeIntervalSinceReferenceDate: 100_000)
        let past = [4000, 3000, 2000, 60].map { now.addingTimeInterval(-$0) }
        #expect(Refusal.mayRestart([], now: now))
        #expect(!Refusal.mayRestart(past, now: now))
        #expect(Refusal.mayRestart(Array(past.dropLast()), now: now))
        #expect(Refusal.recent(past, now: now) == Array(past.dropFirst()))
        // A clock that was set back.
        #expect(Refusal.mayRestart([1, 2, 3].map { now.addingTimeInterval($0 * 86400) }, now: now))
    }
}
