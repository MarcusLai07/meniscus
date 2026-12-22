// The Tools widget's converter (docs/widgets/tools.md): units by their exact factors, money by the European Central Bank's
// rates, and how numbers are typed and said. Pure.

import Foundation

public struct ToolUnit: Equatable, Sendable {
    public let id: String
    public let name: String
    /// In metres or in grams.
    let factor: Double
}

public enum ToolQuantity: String, CaseIterable, Sendable {
    case length, weight, temperature, money

    public var name: String { rawValue.capitalized }

    /// Money's are whatever the rates have.
    public var units: [ToolUnit] {
        func unit(_ id: String, _ name: String, _ factor: Double = 1) -> ToolUnit { ToolUnit(id: id, name: name, factor: factor) }
        return switch self {
        case .length: [unit("mm", "mm", 0.001), unit("cm", "cm", 0.01), unit("m", "m"), unit("km", "km", 1000), unit("in", "inches", 0.0254),
                       unit("ft", "feet", 0.3048), unit("yd", "yards", 0.9144), unit("mi", "miles", 1609.344)]
        case .weight: [unit("mg", "mg", 0.001), unit("g", "g"), unit("kg", "kg", 1000), unit("t", "tonnes", 1_000_000),
                       unit("oz", "ounces", 28.349523125), unit("lb", "pounds", 453.59237), unit("st", "stones", 6350.29318)]
        case .temperature: [unit("c", "°C"), unit("f", "°F"), unit("k", "K")]
        case .money: []
        }
    }

    /// What it starts with: the amount, from and to.
    public var start: (amount: String, from: String, to: String) {
        switch self {
        case .length: ("180", "cm", "ft")
        case .weight: ("1", "kg", "lb")
        case .temperature: ("20", "c", "f")
        case .money: ("100", "EUR", "USD")
        }
    }

    /// Nil for a unit it doesn't have, money without rates, or a result no number can hold.
    public func convert(_ amount: Double, from: String, to: String, rates: MoneyRates? = nil) -> Double? {
        let result: Double
        if self == .money {
            guard let one = rates?.rates[from], let other = rates?.rates[to] else { return nil }
            result = amount / one * other
        } else {
            guard let one = units.first(where: { $0.id == from }), let other = units.first(where: { $0.id == to }) else { return nil }
            if self == .temperature {
                let celsius = from == "f" ? (amount - 32) * 5 / 9 : from == "k" ? amount - 273.15 : amount
                result = to == "f" ? celsius * 9 / 5 + 32 : to == "k" ? celsius + 273.15 : celsius
            } else {
                result = amount * one.factor / other.factor
            }
        }
        return result.isFinite ? result : nil
    }
}

public enum ToolNumber {
    /// What was typed. `decimal` is the person's own mark; the other one groups thousands where it stands before three digits,
    /// and is taken as the decimal mark anywhere else.
    public static func parse(_ text: String, decimal: String) -> Double? {
        var text = text.filter { !$0.isWhitespace && $0 != "'" && $0 != "’" }.replacingOccurrences(of: "−", with: "-")
        guard !text.isEmpty, text.count <= 24 else { return nil }
        let mark: Character = decimal == "," ? "," : ".", other: Character = mark == "," ? "." : ","
        if text.contains(other) {
            let whole = text.split(separator: mark, maxSplits: 1, omittingEmptySubsequences: false)[0]
            let groups = whole.split(separator: other, omittingEmptySubsequences: false)
            let grouping = text.contains(mark) || groups.count > 2 || groups.dropFirst().allSatisfy { $0.count == 3 } && groups.first != "0" && groups.first != "-0"
            text = grouping ? text.filter { $0 != other } : String(text.map { $0 == other ? mark : $0 })
        }
        if mark == "," { text = text.replacingOccurrences(of: ",", with: ".") }
        guard text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == "." || $0 == "-") }), let value = Double(text), value.isFinite else { return nil }
        return value
    }

    /// Money with its two places; anything else with what says something.
    public static func words(_ value: Double, money: Bool, decimal: String) -> String {
        guard value.isFinite else { return "" }
        let size = abs(value)
        var text: String
        if value == 0 { text = money ? "0.00" : "0" }
        else if size >= 1e12 || size < 1e-6 { text = String(format: "%.4g", value) }
        else if size < (money ? 0.01 : 1) { text = String(format: "%.*f", min(max(3 - Int(floor(log10(size))), 0), 10), value) }
        else { text = String(format: "%.2f", value) }
        if !money, text.contains("."), !text.contains("e") {
            while text.hasSuffix("0") { text.removeLast() }
            if text.hasSuffix(".") { text.removeLast() }
        }
        if text == "-0" { text = "0" }
        return decimal == "," ? text.replacingOccurrences(of: ".", with: ",") : text
    }
}

/// The euro's rates of one day, as the European Central Bank published them.
public struct MoneyRates: Codable, Equatable, Sendable {
    /// "2026-12-21".
    public let day: String
    /// What one euro is in each, the euro among them.
    public let rates: [String: Double]
    public let fetched: Date

    public init(day: String, rates: [String: Double], fetched: Date) { (self.day, self.rates, self.fetched) = (day, rates, fetched) }

    /// Frankfurter's answer: a list of `{date, base, quote, rate}`. Nil unless it holds rates of one day for the euro.
    public init?(answer: Data, fetched: Date) {
        struct Line: Decodable { var date: String, base: String, quote: String, rate: Double }
        guard answer.count <= 200_000, let lines = try? JSONDecoder().decode([Line].self, from: answer), lines.count <= 300 else { return nil }
        let good = lines.filter { line in
            line.base == "EUR" && Self.isCode(line.quote) && line.rate.isFinite && line.rate > 0 && Self.parts(line.date) != nil
        }
        // One that is no longer published stays at an older day: left out.
        guard let day = good.map(\.date).max() else { return nil }
        var rates = ["EUR": 1.0]
        for line in good where line.date == day && line.quote != "EUR" { rates[line.quote] = line.rate }
        guard rates.count > 1 else { return nil }
        self.init(day: day, rates: rates, fetched: fetched)
    }

    private static func isCode(_ code: String) -> Bool { code.count == 3 && code.allSatisfy { $0.isASCII && $0.isUppercase } }

    private static func parts(_ day: String) -> (year: Int, month: Int, day: Int)? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard day.count == 10, parts.count == 3, (1 ... 12).contains(parts[1]), (1 ... 31).contains(parts[2]) else { return nil }
        return (parts[0], parts[1], parts[2])
    }

    /// Asked for again after a day.
    public func isOld(_ now: Date) -> Bool { !(0 ..< 86400).contains(now.timeIntervalSince(fetched)) }

    public var currencies: [String] { rates.keys.sorted() }

    /// "21 Dec", with the year where it isn't this one.
    public func dayWords(_ now: Date) -> String {
        guard let parts = Self.parts(day) else { return day }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        let words = "\(parts.day) \(months[parts.month - 1])"
        return Calendar(identifier: .gregorian).component(.year, from: now) == parts.year ? words : "\(words) \(parts.year)"
    }
}
