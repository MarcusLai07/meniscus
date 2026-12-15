// Arrangement (docs/ENGINE.md 3, stage 2): what the user wants hidden, the covers that hide
// it, and where widgets fit between what blocks them (4.4). Pure.

import CoreGraphics

/// What the user wants, kept between runs.
public struct Wishes: Codable, Hashable, Sendable {
    /// Items covered on the bar and listed in the reveal bar below it.
    public var hidden: Set<ItemID>
    /// What each hidden item sat before, to put it back there when it is shown again
    /// (`Order`). Kept until it is back.
    public var homes: [ItemID: ItemID]

    public init(hidden: Set<ItemID> = [], homes: [ItemID: ItemID] = [:]) {
        self.hidden = hidden
        self.homes = homes
    }

    /// Wishes saved before there were homes have none.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        hidden = try values.decode(Set<ItemID>.self, forKey: .hidden)
        homes = try values.decodeIfPresent([ItemID: ItemID].self, forKey: .homes) ?? [:]
    }

    public func isHidden(_ item: Item) -> Bool {
        Self.canHide(item) && hidden.contains(item.id)
    }

    /// Everything but what the pill already covers and the system's overflow indicator.
    public static func canHide(_ item: Item) -> Bool {
        if Plan.pillKinds.contains(item.kind) { return false }
        if case .overflow = item.kind { return false }
        return true
    }
}

/// Hidden items next to each other, under one cover.
public struct HiddenRun: Hashable, Sendable {
    public var items: [Item]
    public var rect: CGRect

    public init(items: [Item], rect: CGRect) {
        self.items = items
        self.rect = rect
    }
}

public enum Arrange {
    /// The covers over hidden items (D1 a): one per run of hidden items with nothing shown
    /// between them and no wide gap (the notch is one). Items' frames overlap their
    /// neighbours' by a point or two, so a cover meets a shown neighbour halfway through the
    /// overlap. Like the menus cover, it is plain bar on a theme with an opaque bar and a
    /// pill otherwise.
    public static func hiddenRuns(_ snapshot: BarSnapshot, wishes: Wishes, theme: Theme) -> [HiddenRun] {
        let bar = snapshot.display.barRect
        let items = snapshot.items.filter { onBar($0, bar) }
        var runs: [HiddenRun] = []
        var index = 0
        while index < items.count {
            guard wishes.isHidden(items[index]) else {
                index += 1
                continue
            }
            var end = index
            while end + 1 < items.count, wishes.isHidden(items[end + 1]),
                  items[end + 1].frame.minX - items[end].frame.maxX <= Plan.groupGap { end += 1 }
            var lower = items[index].frame.minX
            var upper = items[end].frame.maxX
            if index > 0, items[index - 1].frame.maxX > lower { lower = (lower + items[index - 1].frame.maxX) / 2 }
            if end + 1 < items.count, items[end + 1].frame.minX < upper { upper = (upper + items[end + 1].frame.minX) / 2 }
            let rect = theme.opaqueBar
                ? CGRect(x: lower, y: bar.minY, width: upper - lower, height: bar.height)
                : CGRect(x: lower, y: bar.minY + theme.inset, width: upper - lower, height: bar.height - 2 * theme.inset)
            runs.append(HiddenRun(items: Array(items[index...end]), rect: rect))
            index = end + 1
        }
        return runs
    }

    /// The spans of a bar that nothing uses, left to right, each kept `theme.gap` clear of
    /// what blocks it (4.4): the app menus up to `menusEnd` (the "⋯" button when they are
    /// covered), the notch, every item (hidden ones and what expanded overflow shows
    /// included, 006 D), the pill, the recording dot's place at the far right, and `others`:
    /// windows that other apps float over the bar.
    public static func freeSpans(_ snapshot: BarSnapshot, theme: Theme, menusEnd: CGFloat, pill: CGRect?,
                                 others: [CGRect] = []) -> [ClosedRange<CGFloat>] {
        let bar = snapshot.display.barRect
        var blocked: [ClosedRange<CGFloat>] = [bar.minX...menusEnd, (bar.maxX - recordingDot)...bar.maxX]
        if let notch = snapshot.display.notch {
            blocked.append(notch)
            // Long menus carry on past the notch, where no cover reaches (seen live 2026-12-15).
            if let menus = snapshot.menus, menus.upperBound > notch.upperBound {
                blocked.append(notch.upperBound...(menus.upperBound + theme.padding))
            }
        }
        if let pill { blocked.append(pill.minX...pill.maxX) }
        blocked += snapshot.items.filter { onBar($0, bar) }.map { $0.frame.minX...$0.frame.maxX }
        blocked += others.map { $0.intersection(bar) }.filter { !$0.isEmpty }.map { $0.minX...$0.maxX }

        var free: [ClosedRange<CGFloat>] = []
        var cursor = bar.minX
        for span in blocked.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            let lower = cursor + theme.gap
            let upper = span.lowerBound - theme.gap
            if upper > lower { free.append(lower...upper) }
            cursor = max(cursor, span.upperBound)
        }
        if bar.maxX - theme.gap > cursor + theme.gap { free.append((cursor + theme.gap)...(bar.maxX - theme.gap)) }
        return free
    }

    /// Where a widget `width` wide goes: at the start of the first free span after the menus
    /// that holds it, at the pill's height. Nil when none does: the widget waits rather than
    /// covering something (the LeftBar folded or hid instead of moving, SPEC 4.4).
    public static func place(width: CGFloat, in spans: [ClosedRange<CGFloat>], snapshot: BarSnapshot, theme: Theme) -> CGRect? {
        guard let span = spans.first(where: { $0.upperBound - $0.lowerBound >= width }) else { return nil }
        let bar = snapshot.display.barRect
        return CGRect(x: span.lowerBound.rounded(.up), y: bar.minY + theme.inset, width: width, height: bar.height - 2 * theme.inset)
    }

    /// Places several widgets, most wanted first. Each gives the widths it can take, widest
    /// first; one that fits nowhere gets nil and leaves its room to the rest. `kept` is where
    /// each was: it stays there while nothing is in the way, so that it doesn't jump with the
    /// length of every app's menus (seen live 2026-12-16).
    public static func place(widgets: [[CGFloat]], keeping kept: [CGRect?] = [], in spans: [ClosedRange<CGFloat>],
                             snapshot: BarSnapshot, theme: Theme) -> [CGRect?] {
        var spans = spans
        return widgets.enumerated().map { number, widths in
            let old = number < kept.count ? kept[number]?.minX : nil
            for width in widths {
                let same = old.flatMap { x in spans.contains { $0.lowerBound <= x && x + width <= $0.upperBound } ? x : nil }
                guard var rect = place(width: width, in: same.map { [$0...($0 + width)] } ?? spans, snapshot: snapshot, theme: theme) else { continue }
                if let same { rect.origin.x = same }
                guard let index = spans.firstIndex(where: { $0.contains(rect.minX) }) else { continue }
                let span = spans[index], before = rect.minX - theme.gap, after = rect.maxX + theme.gap
                spans.replaceSubrange(index...index, with: (before > span.lowerBound ? [span.lowerBound...before] : [])
                    + (after < span.upperBound ? [after...span.upperBound] : []))
                return rect
            }
            return nil
        }
    }

    /// Where the menus end for widgets: after the "⋯" button when the menus are covered by
    /// plain bar (widgets may sit on it), after the cover when it is a pill, after the titles
    /// when they show. Nil when this bar's menus or items aren't all known, or the menus are only
    /// guessed from another display's bar: a widget there could sit on them.
    public static func menusEnd(_ snapshot: BarSnapshot, cover: MenusCover?, theme: Theme) -> CGFloat? {
        guard snapshot.itemsComplete else { return nil }
        if let cover { return theme.opaqueBar ? cover.button.maxX : cover.rect.maxX }
        guard snapshot.menusSource == .read else { return nil }
        return snapshot.menus.map { $0.upperBound + theme.padding }
    }

    /// The far right, where the recording dot draws above everything (4.1).
    public static let recordingDot: CGFloat = 28

    /// Another menu bar manager can list items it shows elsewhere; those aren't this bar's.
    static func onBar(_ item: Item, _ bar: CGRect) -> Bool {
        item.frame.midY >= bar.minY && item.frame.midY <= bar.maxY
    }
}
