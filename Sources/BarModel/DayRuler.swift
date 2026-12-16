// The Timeline's rules (docs/TIMELINE.md): which hours the ruler covers, where events sit on it, and
// which the pointer is on. Pure.

import CoreGraphics
import Foundation

public struct DayRuler: Equatable, Sendable {
    /// What it covers, from top to bottom.
    public let start: Date
    public let end: Date
    public let height: CGFloat

    /// The day's ordinary hours, longer when there is something before or after, or when it is.
    public static let usual = 8 ... 20
    /// The least an event is drawn: a short one can still be seen and pointed at.
    public static let least: CGFloat = 8

    public init(_ events: [AgendaEvent], now: Date, height: CGFloat, calendar: Calendar = .current) {
        let day = calendar.startOfDay(for: now)
        let next = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86400)
        func hour(_ hour: Int) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day.addingTimeInterval(Double(hour) * 3600) }
        let timed = events.filter { !$0.allDay && $0.start < next && ($0.end > day || $0.start == day) }
        let first = (timed.map(\.start) + [now, hour(Self.usual.lowerBound)]).min()!, last = (timed.map(\.end) + [now, hour(Self.usual.upperBound)]).max()!
        let floor = calendar.dateInterval(of: .hour, for: max(first, day))?.start ?? day
        let hours = calendar.dateInterval(of: .hour, for: min(last, next))
        start = max(floor, day)
        end = min(hours.map { $0.start == last ? $0.start : $0.end } ?? next, next)
        self.height = height
    }

    /// Points for an hour.
    public var hour: CGFloat { height / CGFloat(end.timeIntervalSince(start) / 3600) }

    public func y(_ date: Date) -> CGFloat {
        let part = date.timeIntervalSince(start) / end.timeIntervalSince(start)
        return height * CGFloat(min(max(part, 0), 1))
    }

    /// The full hours, the quarters between them included when `quarters`.
    public func marks(quarters: Bool = false) -> [Date] {
        Array(stride(from: start.timeIntervalSinceReferenceDate, through: end.timeIntervalSinceReferenceDate, by: quarters ? 900 : 3600))
            .map(Date.init(timeIntervalSinceReferenceDate:))
    }

    // MARK: Events

    public struct Block: Hashable, Sendable, Identifiable {
        public var event: AgendaEvent
        public var top: CGFloat
        public var bottom: CGFloat
        /// Events at the same time share the width.
        public var lane: Int
        public var lanes: Int
        public var id: String { event.id }
    }

    /// The day's events with a time, from the top down. One goes in the first lane that is free, and all that
    /// overlap, also by way of another, are equally wide.
    public func blocks(_ events: [AgendaEvent]) -> [Block] {
        var blocks: [Block] = [], group = 0, ends: [CGFloat] = []
        func close() {
            for index in group ..< blocks.count { blocks[index].lanes = ends.count }
            (group, ends) = (blocks.count, [])
        }
        for event in events.filter({ !$0.allDay && $0.start <= end && ($0.end > start || $0.start >= start) })
            .sorted(by: { ($0.start, $1.end, $0.title) < ($1.start, $0.end, $1.title) })
        {
            let top = min(y(event.start), height - Self.least), bottom = max(y(event.end), top + Self.least)
            if let last = ends.max(), top >= last { close() }
            let lane = ends.firstIndex { $0 <= top } ?? ends.count
            if lane == ends.count { ends.append(bottom) } else { ends[lane] = bottom }
            blocks.append(Block(event: event, top: top, bottom: bottom, lane: lane, lanes: 1))
        }
        close()
        return blocks
    }

    /// The events at a height, or the nearest one within `reach`.
    public static func hit(_ blocks: [Block], at y: CGFloat, reach: CGFloat = 10) -> [Block] {
        let there = blocks.filter { $0.top <= y && y <= $0.bottom }
        if !there.isEmpty { return there }
        func distance(_ block: Block) -> CGFloat { max(block.top - y, y - block.bottom) }
        return blocks.min { distance($0) < distance($1) }.flatMap { distance($0) <= reach ? [$0] : nil } ?? []
    }

    /// How much a mark grows when the pointer is `distance` away: all at 0, nothing from `reach` on.
    public static func swell(_ distance: CGFloat, reach: CGFloat = 48) -> CGFloat {
        abs(distance) >= reach ? 0 : (1 + cos(.pi * distance / reach)) / 2
    }
}
