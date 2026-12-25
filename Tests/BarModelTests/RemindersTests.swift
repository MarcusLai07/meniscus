import Foundation
import Testing
@testable import BarModel

@Suite struct RemindersTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Thursday 17 December 2026, ten in the morning.
    private var now: Date { at(17, 10) }
    private func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func read(_ text: String) -> ReminderText { ReminderText.parse(text, now: now, calendar: calendar) }

    @Test func daysAndTimesAtTheEnd() {
        #expect(read("Buy milk tomorrow 9am") == ReminderText(title: "Buy milk", due: at(18, 9), timed: true))
        #expect(read("Buy milk 9am tomorrow") == ReminderText(title: "Buy milk", due: at(18, 9), timed: true))
        #expect(read("Buy milk tomorrow") == ReminderText(title: "Buy milk", due: at(18)))
        #expect(read("Call  the bank today at 14:30") == ReminderText(title: "Call the bank", due: at(17, 14, 30), timed: true))
        #expect(read("Water plants friday 9") == ReminderText(title: "Water plants", due: at(18, 9), timed: true))
        #expect(read("Report on Monday") == ReminderText(title: "Report", due: at(21)))
        #expect(read("Report on mon") == ReminderText(title: "Report", due: at(21)))
        #expect(read("Gym thursday") == ReminderText(title: "Gym", due: at(24)))
        #expect(read("Gym thursday 6pm") == ReminderText(title: "Gym", due: at(17, 18), timed: true))
    }

    @Test func aTimeAloneIsTheNextOne() {
        #expect(read("bank at 4") == ReminderText(title: "bank", due: at(17, 16), timed: true))
        #expect(read("bank at 11") == ReminderText(title: "bank", due: at(17, 11), timed: true))
        #expect(read("Stand up 9am") == ReminderText(title: "Stand up", due: at(18, 9), timed: true))
        #expect(read("Lunch 12pm") == ReminderText(title: "Lunch", due: at(17, 12), timed: true))
        #expect(read("Sleep 12am") == ReminderText(title: "Sleep", due: at(18, 0), timed: true))
    }

    @Test func whatIsntUnderstoodStaysInTheTitle() {
        for text in ["Read chapter 9", "Pay 2.50", "Plan next friday", "Buy a hat for the sun", "He sat", "Room 25:00", "tomorrow", "9am", "Look at 13pm", "Meet at 9:75", ""] {
            #expect(read(text) == ReminderText(title: text), "\(text)")
        }
        #expect(read("Tomorrow never dies today").title == "Tomorrow never dies")
    }

    private var items: [ReminderItem] {
        [ReminderItem(id: "a", title: "Plants", due: at(17, 18), timed: true), ReminderItem(id: "b", title: "Bank", due: at(17, 9), timed: true),
         ReminderItem(id: "c", title: "Someday"), ReminderItem(id: "d", title: "Old", due: at(14)), ReminderItem(id: "e", title: "Any time", due: at(17)),
         ReminderItem(id: "f", title: "Later", due: at(20))]
    }

    @Test func overdueFirstThenByWhen() {
        #expect(ReminderRules.sorted(items, at: now, calendar).map(\.id) == ["d", "b", "a", "e", "f", "c"])
        #expect(items.filter { $0.isForToday(at: now, calendar) }.map(\.id).sorted() == ["a", "b", "d", "e"])
        #expect(items.filter { $0.isOverdue(at: now, calendar) }.map(\.id).sorted() == ["b", "d"])
    }

    @Test func aTimedOneIsSaidForAFewMinutes() {
        #expect(ReminderRules.justDue(items, at: at(17, 9, 2)).map(\.id) == ["b"])
        #expect(ReminderRules.justDue(items, at: at(17, 9, 5)).isEmpty)
        // One after the other: the later one is said, and the earlier one still waits.
        #expect(ReminderRules.justDue(items + [ReminderItem(id: "g", title: "Tea", due: at(17, 9, 1), timed: true)], at: at(17, 9, 2)).map(\.id) == ["g", "b"])
        #expect(ReminderRules.justDue(items, at: at(17, 8, 59)).isEmpty)
        #expect(ReminderRules.nextChange(items, after: at(17, 9, 2), calendar) == at(17, 9, 5))
        #expect(ReminderRules.nextChange(items, after: now, calendar) == at(17, 18))
        #expect(ReminderRules.nextChange([], after: now, calendar) == at(18))
    }

    @Test func daysInWords() {
        #expect(ReminderRules.day(at(17, 23), at: now, calendar) == "Today")
        #expect(ReminderRules.day(at(18), at: now, calendar) == "Tomorrow")
        #expect(ReminderRules.day(at(16), at: now, calendar) == "Yesterday")
        #expect(ReminderRules.day(at(21), at: now, calendar) == "Monday")
        #expect(ReminderRules.day(at(3), at: now, calendar) == "3 Dec")
        #expect(ReminderRules.day(at(33), at: now, calendar) == "2 Jan 2027")
    }
}
