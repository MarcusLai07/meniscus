// The words' looks (docs/THEMES.md): every text on the bar, in the panels, the Timeline and the player asks the theme for its
// font, so all of it follows the text's size and weight in Settings › Look. The clock's faces have fonts of their own, which follow
// it too. Symbols don't. The sound and signing in do only as Liquid draws them, and Settings only as Liquid draws it, from the
// next time it opens.

import AppKit
import BarModel
import SwiftUI

extension Theme {
    /// `digits`: all as wide, for numbers that change.
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular, rounded: Bool = false, digits: Bool = false) -> Font {
        let size = textLook.size(size), weight = self.weight(weight)
        let font = switch kit {
        case .standard: Font.system(size: size, weight: weight, design: rounded ? .rounded : .default)
        case .liquid: Font.system(size: size, weight: weight, design: .rounded)
        }
        return digits ? font.monospacedDigit() : font
    }

    private func weight(_ drawn: Font.Weight) -> Font.Weight {
        let all: [Font.Weight] = [.ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black]
        return all.firstIndex(of: drawn).map { all[textLook.weight($0, kit)] } ?? drawn
    }

    /// How wide a text in `font(size)` is, for a piece that has to be as wide before it is drawn.
    func width(of text: String, _ size: CGFloat) -> CGFloat {
        let size = textLook.size(size), weight: NSFont.Weight = textLook.isBold ? .medium : .regular
        let font = switch kit {
        case .standard: NSFont.systemFont(ofSize: size)
        case .liquid:
            NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size, weight: weight)
        }
        return (text as NSString).size(withAttributes: [.font: font]).width
    }
}
