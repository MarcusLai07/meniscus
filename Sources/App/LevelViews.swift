// How green, yellow and red are drawn (docs/THEMES.md, "Colours by level"). Each gives nil, or the theme's own, while they are off.

import BarModel
import SwiftUI

extension Theme {
    /// One spot of it: a drop, a column, a symbol.
    func level(_ strain: Double?) -> RGBA? { levels ? strain.map(LevelColour.colour) : nil }

    /// A bar, or liquid in a vessel, that stands at `strain`. `fallsShort`: less of it is worse, as of a charge.
    func pour(_ strain: Double?, fallsShort: Bool = false) -> LinearGradient? {
        guard levels, let strain else { return nil }
        return LinearGradient(colors: LevelColour.along(strain, fallsShort: fallsShort).map { Color($0) }, startPoint: .leading, endPoint: .trailing)
    }

    /// The last hours, each moment in the colour of its own value.
    func pour(_ past: Past, _ scale: LevelScale?, top: Double) -> LinearGradient? {
        guard levels, let scale, !past.stretches.isEmpty else { return nil }
        return LinearGradient(stops: past.colours(scale, top: top).map { Gradient.Stop(color: Color($0.colour), location: $0.x) }, startPoint: .leading, endPoint: .trailing)
    }
}
