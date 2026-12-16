import BarModel
import Testing

@Suite("What is kept about each app")
struct KeptTests {
    @Test("An answer is asked for once")
    func once() {
        var kept = Kept<Int32, String>(), asked = 0
        for second in 0 ..< 200 {
            #expect(kept.value(for: 7, now: Double(second)) { asked += 1; return "one" } == "one")
        }
        #expect(asked == 1)
    }

    @Test("A no is asked again at first, then once a minute")
    func no() {
        var kept = Kept<Int32, String>(), asked: [Int] = []
        for second in stride(from: 0, to: 200, by: 2) {
            #expect(kept.value(for: 7, now: Double(second)) { asked.append(second); return nil } == nil)
        }
        #expect(asked == [0, 2, 4, 6, 8, 10, 70, 130, 190])
        #expect(kept.value(for: 7, now: 400) { "now it has" } == "now it has")
    }

    @Test("A number that went away is another app when it comes back")
    func reused() {
        var kept = Kept<Int32, String>()
        _ = kept.value(for: 7, now: 0) { "one" }
        _ = kept.value(for: 8, now: 0) { "two" }
        kept.keep(only: [8])
        #expect(kept.value(for: 7, now: 1) { "three" } == "three")
        #expect(kept.value(for: 8, now: 1) { "four" } == "two")
    }

    @Test("What was said can be forgotten, and is asked again at once")
    func forgets() {
        var kept = Kept<Int, String>(), asked = 0
        for now in [0.0, 5, 20, 30] { _ = kept.value(for: 1, now: now) { asked += 1; return nil } }
        #expect(asked == 2)
        kept.forget(1)
        #expect(kept.value(for: 1, now: 31) { "yes" } == "yes")
    }
}
