// How large and heavy the words are on the bar, in its panels, on the Timeline and in the player (docs/THEMES.md). The design
// is drawn with the large ones, in bold.

import CoreGraphics

public struct TextLook: Hashable, Sendable {
    public enum Size: String, CaseIterable, Sendable {
        case small, medium, large

        public var name: String { rawValue.capitalized }

        fileprivate var scale: CGFloat {
            switch self {
            case .small: 0.85
            case .medium: 0.92
            case .large: 1
            }
        }
    }

    public var size: Size
    /// Liquid's heavier words. The other styles have none.
    public var isBold: Bool

    public init(size: Size = .large, isBold: Bool = true) { (self.size, self.isBold) = (size, isBold) }

    /// Nothing is made smaller than this.
    private static let least: CGFloat = 9.5

    /// In half points. What a figure has above 20 shrinks more, as it has more to give.
    public func size(_ drawn: CGFloat) -> CGFloat {
        guard size != .large else { return drawn }
        let scaled = min(drawn, 20) * size.scale + max(drawn - 20, 0) * size.scale * size.scale * size.scale
        return max(min(drawn, Self.least), (scaled * 2).rounded() / 2)
    }

    /// Both by their place from ultra light, 0, to black, 8. Regular is 3 and semibold 5.
    public func weight(_ drawn: Int, _ kit: Kit) -> Int {
        switch kit {
        // A cut style's own weights are part of how it looks.
        case .standard, .cut: drawn
        case .liquid: isBold ? min(drawn + 1, 8) : drawn > 3 ? min(drawn - 1, 5) : drawn
        }
    }
}
