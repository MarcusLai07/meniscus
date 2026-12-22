// The Photos widget (docs/widgets/photos.md), as far as it can be worked out without the library: how it turns and counts.

public enum PhotoTurns {
    /// In minutes; 0 is only by hand.
    public static let choices = [5, 30, 60, 0]

    public static func interval(_ stored: Int?) -> Int { stored.flatMap { choices.contains($0) ? $0 : nil } ?? 30 }

    public static func name(_ minutes: Int) -> String {
        switch minutes {
        case 0: "By hand"
        case 60: "1 hour"
        default: "\(minutes) min"
        }
    }

    /// `step` along, round from either end.
    public static func index(_ index: Int, by step: Int, of count: Int) -> Int {
        count > 0 ? ((index + step) % count + count) % count : 0
    }

    /// The ones after it that a card shows small: up to `most`, without the one shown.
    public static func after(_ index: Int, of count: Int, most: Int = 4) -> [Int] {
        count > 1 ? (1 ... min(most, count - 1)).map { self.index(index, by: $0, of: count) } : []
    }
}
