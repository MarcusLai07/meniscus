// The words' looks (docs/THEMES.md): every text on the bar, in the panels, the Timeline and the player asks the theme for its
// font. Symbols, the clock's faces, the sound panel, signing in and Settings don't.

import AppKit
import BarModel
import SwiftUI

extension Theme {
    /// `digits`: all as wide, for numbers that change.
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular, rounded: Bool = false, digits: Bool = false) -> Font {
        let font = switch kit {
        case .standard: Font.system(size: size, weight: weight, design: rounded ? .rounded : .default)
        case .liquid: Font.system(size: size, weight: Self.heavier(weight), design: .rounded)
        }
        return digits ? font.monospacedDigit() : font
    }

    private static func heavier(_ weight: Font.Weight) -> Font.Weight {
        let all: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        return all.firstIndex(of: weight).map { all[min($0 + 1, all.count - 1)] } ?? weight
    }

    /// How wide a text in `font(size)` is, for a piece that has to be as wide before it is drawn.
    func width(of text: String, _ size: CGFloat) -> CGFloat {
        let font = switch kit {
        case .standard: NSFont.systemFont(ofSize: size)
        case .liquid:
            NSFont.systemFont(ofSize: size, weight: .medium).fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size, weight: .medium)
        }
        return (text as NSString).size(withAttributes: [.font: font]).width
    }
}
