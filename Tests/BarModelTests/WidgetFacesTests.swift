import Foundation
import Testing
@testable import BarModel

@Suite struct WidgetFacesTests {
    private let now = Date(timeIntervalSince1970: 1_797_501_600)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func aFaceThatIsNotThereGivesTheFirst() {
        #expect(WidgetKind.system.face(stored: nil) == "all")
        #expect(WidgetKind.system.face(stored: "heat") == "heat")
        #expect(WidgetKind.system.face(stored: "rain") == "all")
        #expect(WidgetKind.notes.face(stored: "heat") == "")
        #expect(WidgetKind.tools.face(stored: "colour") == "colour")
    }

    @Test func noTwoFacesOfAWidgetAreTheSame() {
        for kind in WidgetKind.allCases {
            #expect(Set(kind.faces.map(\.id)).count == kind.faces.count && Set(kind.faces.map(\.name)).count == kind.faces.count)
            #expect(kind.faces.count != 1)
        }
    }

    @Test func degreesFollowMacOSUntilChosen() {
        #expect(DegreeUnit(stored: nil).isFahrenheit(system: true) && !DegreeUnit(stored: nil).isFahrenheit(system: false))
        #expect(!DegreeUnit(stored: "celsius").isFahrenheit(system: true))
        #expect(DegreeUnit(stored: "fahrenheit").isFahrenheit(system: false))
        #expect(DegreeUnit(stored: "kelvin") == .automatic)
    }

    @Test func remindersAreCountedAsChosen() {
        let items = [ReminderItem(id: "late", title: "", due: now.addingTimeInterval(-3600), timed: true), ReminderItem(id: "soon", title: "", due: now.addingTimeInterval(3600), timed: true),
                     ReminderItem(id: "later", title: "", due: now.addingTimeInterval(3 * 86400), timed: true), ReminderItem(id: "never", title: "")]
        func count(_ face: String) -> Int? { ReminderRules.count(items, face: face, at: now, utc) }
        #expect(count("today") == 2)
        #expect(count("overdue") == 1)
        #expect(count("all") == 4)
        #expect(count("icon") == nil)
    }

    @Test func theChanceOfRainIsTheHighestToCome() {
        // One that is over, one within twelve hours, and one after them.
        let odd = [0: 90, 6: 40, 18: 80]
        let hours = (0 ... 20).map { (index: Int) -> Forecast.Step in
            Forecast.Step(time: now.addingTimeInterval(Double(index) * 3600 - 1800), chance: odd[index] ?? 10)
        }
        #expect(Forecast(now: .init(isDay: true), hours: hours).chance(after: now) == 40)
        #expect(Forecast(now: .init(isDay: true), hours: []).chance(after: now) == nil)
    }
}
