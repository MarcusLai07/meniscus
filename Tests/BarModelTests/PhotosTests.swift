import Testing
@testable import BarModel

@Suite struct PhotosTests {
    @Test func turningGoesRound() {
        #expect(PhotoTurns.index(0, by: -1, of: 4) == 3)
        #expect(PhotoTurns.index(3, by: 1, of: 4) == 0)
        #expect(PhotoTurns.index(2, by: 1, of: 0) == 0)
        #expect(PhotoTurns.after(6, of: 8) == [7, 0, 1, 2])
        #expect(PhotoTurns.after(0, of: 3) == [1, 2])
        #expect(PhotoTurns.after(0, of: 1).isEmpty)
    }

    @Test func intervals() {
        #expect(PhotoTurns.interval(nil) == 30)
        #expect(PhotoTurns.interval(0) == 0)
        #expect(PhotoTurns.interval(7) == 30)
        #expect(PhotoTurns.choices.map(PhotoTurns.name) == ["5 min", "30 min", "1 hour", "By hand"])
    }
}
