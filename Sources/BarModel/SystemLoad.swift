// What the System widget works out from the Mac's own counters (docs/WIDGETS.md). Pure.

import Foundation

/// The processors' ticks since the Mac started.
public struct CPUTicks: Equatable, Sendable {
    public var busy: UInt64, idle: UInt64

    public init(busy: UInt64, idle: UInt64) { (self.busy, self.idle) = (busy, idle) }

    /// How busy they were since `before`, 0 to 1; nil when no time went by, or a counter began again.
    public func load(since before: CPUTicks) -> Double? {
        guard busy >= before.busy, idle >= before.idle else { return nil }
        let busy = Double(busy - before.busy), all = busy + Double(idle - before.idle)
        return all > 0 ? busy / all : nil
    }
}

/// The bytes that came and went over the network since the Mac started.
public struct NetworkBytes: Equatable, Sendable {
    public var received: UInt64, sent: UInt64

    public init(received: UInt64, sent: UInt64) { (self.received, self.sent) = (received, sent) }

    /// In bytes a second; nil when an interface went away and took its count along.
    public func rate(since before: NetworkBytes, over seconds: TimeInterval) -> (down: Double, up: Double)? {
        guard seconds > 0, received >= before.received, sent >= before.sent else { return nil }
        return (Double(received - before.received) / seconds, Double(sent - before.sent) / seconds)
    }
}

/// Apple's four levels.
public enum HeatLevel: Int, CaseIterable, Sendable {
    case normal, warm, hot, critical

    public var name: String {
        switch self {
        case .normal: "Normal"
        case .warm: "Warm"
        case .hot: "Hot"
        case .critical: "Critical"
        }
    }

    public var note: String {
        switch self {
        case .normal: "The Mac runs at full speed."
        case .warm: "The Mac may slow down a little."
        case .hot: "The Mac slows down to cool off."
        case .critical: "The Mac needs to cool off now."
        }
    }
}

/// The heat sensors' readings, by the names macOS gives them.
public struct Temperatures: Equatable, Sendable {
    /// In degrees Celsius. The chip's hottest place, and the battery's.
    public var chip: Double?, battery: Double?

    public init(chip: Double? = nil, battery: Double? = nil) { (self.chip, self.battery) = (chip, battery) }

    /// Some sensors answer with nonsense while the part they are in sleeps, below zero as a rule (seen 2026-12-22).
    public init(_ readings: [(name: String, degrees: Double)]) {
        let sane = readings.filter { 5 ..< 130 ~= $0.degrees }
        chip = sane.filter { $0.name.hasPrefix("PMU tdie") || $0.name.contains("SOC MTR") || $0.name.contains("ACC MTR") }.map(\.degrees).max()
        battery = sane.filter { $0.name.hasPrefix("gas gauge battery") }.map(\.degrees).max()
    }
}

public enum SystemWords {
    /// "11.4 GB", "812 MB". `size`: 1024 for memory, 1000 for a disk, as macOS counts them.
    public static func bytes(_ bytes: Double, by size: Double) -> String {
        let units = ["B", "KB", "MB", "GB", "TB"]
        var value = max(bytes, 0), unit = 0
        // Before it would be written with four digits.
        while value >= 999.5, unit < units.count - 1 { (value, unit) = (value / size, unit + 1) }
        return "\(figure(value, tenths: unit > 2)) \(units[unit])"
    }

    /// Bytes a second as a figure and its unit: "3.1", "MB/s".
    public static func rate(_ bytes: Double) -> (value: String, unit: String) {
        guard bytes >= 999.5 else { return ("0", "KB/s") }
        let (value, unit) = bytes < 999_500 ? (bytes / 1000, "KB/s") : (bytes / 1_000_000, "MB/s")
        return (figure(value, tenths: unit == "MB/s"), unit)
    }

    /// How far along its scale a rate is, 0 to 1: each tenfold as much again, from 1 KB/s to 100 MB/s.
    public static func level(ofRate bytes: Double) -> Double { bytes < 1000 ? 0 : min(log10(bytes / 1000) / 5, 1) }

    /// "up 4 days", "up 3 hours".
    public static func up(_ seconds: TimeInterval) -> String {
        let (count, unit) = seconds >= 86400 ? (Int(seconds / 86400), "day") : seconds >= 3600 ? (Int(seconds / 3600), "hour") : (max(Int(seconds / 60), 1), "minute")
        return "up \(count) \(unit)\(count == 1 ? "" : "s")"
    }

    private static func figure(_ value: Double, tenths: Bool) -> String {
        tenths && value < 99.95 ? String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value) : "\(Int(value.rounded()))"
    }
}

/// Whether the Mac has been working hard for so long that the tile says so.
public struct BusySpell: Equatable, Sendable {
    public static let level = 0.9, lasting: TimeInterval = 120
    private var since: Date?

    public init() {}

    /// True from `lasting` on, until it is under the level by a little.
    public mutating func isLong(_ load: Double, at now: Date) -> Bool {
        if load < (since == nil ? Self.level : Self.level - 0.1) { since = nil } else if since == nil { since = now }
        return since.map { now.timeIntervalSince($0) >= Self.lasting } ?? false
    }
}
