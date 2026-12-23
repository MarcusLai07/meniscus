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
        case .cut: cutFont(size, weight)
        }
        return digits ? font.monospacedDigit() : font
    }

    private func cutFont(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        guard let cut else { return .system(size: size, weight: weight) }
        let size = max(size * cut.scale, min(size, 9.5))
        return switch cut.face {
        case .mono: .system(size: size, weight: weight, design: .monospaced)
        case .serif: .system(size: size, weight: weight, design: .serif)
        case .condensed: .system(size: size, weight: weight).width(.condensed)
        // Thin strokes would be lost in letters this narrow.
        case .compressed: .system(size: size, weight: weight == .regular || weight == .medium ? .semibold : weight).width(.compressed)
        case .expanded: .system(size: size, weight: weight == .regular ? .medium : weight).width(.expanded)
        }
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
        case .cut: cutFont(size)
        case .liquid:
            NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size, weight: weight)
        }
        return (text as NSString).size(withAttributes: [.font: font]).width
    }

    private func cutFont(_ size: CGFloat) -> NSFont {
        guard let cut else { return .systemFont(ofSize: size) }
        let size = max(size * cut.scale, min(size, 9.5))
        func design(_ design: NSFontDescriptor.SystemDesign) -> NSFont { NSFont.systemFont(ofSize: size, weight: .medium).fontDescriptor.withDesign(design).flatMap { NSFont(descriptor: $0, size: size) } ?? .systemFont(ofSize: size) }
        return switch cut.face {
        case .mono: design(.monospaced)
        case .serif: design(.serif)
        case .condensed: .systemFont(ofSize: size, weight: .medium, width: .condensed)
        case .compressed: .systemFont(ofSize: size, weight: .semibold, width: .compressed)
        case .expanded: .systemFont(ofSize: size, weight: .medium, width: .expanded)
        }
    }
}
