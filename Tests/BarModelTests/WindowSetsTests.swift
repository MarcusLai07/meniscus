import CoreGraphics
import Foundation
import Testing
@testable import BarModel

private let area = CGRect(x: 0, y: 30, width: 1000, height: 600)
private func place(_ app: String, _ x: CGFloat = 0) -> WindowSet.Place { .init(app: app, screen: 0, frame: CGRect(x: x, y: 30, width: 500, height: 600), in: area) }

struct WindowSetsTests {
    @Test func placesAreSharesOfTheScreen() {
        let one = place("a", 500)
        #expect(one.x == 0.5 && one.width == 0.5 && one.height == 1)
        #expect(one.frame(in: CGRect(x: 100, y: 0, width: 2000, height: 1000)) == CGRect(x: 1100, y: 0, width: 1000, height: 1000))
    }

    @Test func setsAreSavedRenamedAndRemoved() throws {
        var sets = try #require(WindowSets.adding("  Writing  ", [place("a"), place("b")], to: []))
        #expect(sets[0].name == "Writing" && sets[0].id == 1)
        sets = WindowSets.renaming(1, "Design", in: sets)
        #expect(sets[0].name == "Design")
        #expect(WindowSets.renaming(1, "   ", in: sets) == sets)
        #expect(WindowSets.read(WindowSets.data(sets)) == sets)
        #expect(WindowSets.removing(1, from: sets).isEmpty)
    }

    @Test func noNameNoWindowOrANinthIsNotSaved() {
        #expect(WindowSets.adding(" ", [place("a")], to: []) == nil)
        #expect(WindowSets.adding("x", [], to: []) == nil)
        var sets: [WindowSet] = []
        for index in 1 ... 8 { sets = WindowSets.adding("s\(index)", [place("a")], to: sets) ?? sets }
        #expect(sets.count == 8)
        #expect(WindowSets.adding("one more", [place("a")], to: sets) == nil)
    }

    @Test func whatIsStoredOddlyIsLeftOut() {
        #expect(WindowSets.read(nil).isEmpty)
        #expect(WindowSets.read(Data("nonsense".utf8)).isEmpty)
        var bad = place("a")
        bad.width = 0
        let long = String(repeating: "n", count: 90)
        let stored = [WindowSet(id: 1, name: "empty", windows: [bad]), WindowSet(id: 2, name: long, windows: [place("a")]), WindowSet(id: 2, name: "twin", windows: [place("a")])]
        let read = WindowSets.read(WindowSets.data(stored))
        #expect(read.count == 1 && read[0].name.count == 30)
    }

    @Test func windowsOfOneAppGoInTheirOrderAndClosedAppsAreLeftOut() {
        let places = [place("a"), place("b"), place("a", 500), place("c")]
        let matched = WindowSets.match(places, open: ["c", "a", "a", "a"])
        #expect(matched.map(\.place) == [0, 2, 3])
        #expect(matched.map(\.window) == [1, 2, 0])
    }

    @Test func whatIsSaid() {
        #expect(WindowSets.said(moved: 0, of: 2) == "None of its apps are open.")
        #expect(WindowSets.said(moved: 1, of: 1) == "Moved 1 window.")
        #expect(WindowSets.said(moved: 2, of: 3).hasPrefix("Moved 2 of 3."))
    }
}
