// How the person's dates and times are written, for everything that shows them once a minute or more often.

import Foundation

/// Made once, and again when the person changes the region or the 24-hour clock in System Settings.
struct ClockWords {
    let weekday = Self.formatter("EEE"), day = Self.formatter("MMMd"), number = Self.formatter("d"), time = Self.formatter("jmm"), half = Self.formatter("a")
    /// The time without AM and PM, where those are set apart.
    let figures: DateFormatter = {
        let formatter = Self.formatter("jmm")
        (formatter.amSymbol, formatter.pmSymbol) = ("", "")
        return formatter
    }()
    /// Counts to twelve.
    let halves = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current)?.contains("a") == true

    private static func formatter(_ template: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter
    }

    private static var made: ClockWords?
    private static let change = NotificationCenter.default.addObserver(forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: .main) { _ in made = nil }

    static var now: ClockWords {
        _ = change
        if let made { return made }
        let words = ClockWords()
        made = words
        return words
    }
}
