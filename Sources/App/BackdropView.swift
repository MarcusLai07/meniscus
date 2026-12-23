// The backdrop (docs/ENGINE.md 4.2): the theme's shapes, drawn at the menu bar's own level so
// the real items stay on top of them (research 004).

import BarModel
import SwiftUI

struct BackdropState: Equatable {
    var theme: Theme = .classic
    /// In the backdrop window's own coordinates (top-left origin).
    var shapes: [BarShape] = []
    /// Where a cover over hidden items draws the shapes itself: under its glass they would show as a
    /// dark smear.
    var holes: [CGRect] = []
}

final class BackdropModel: ObservableObject {
    @Published private(set) var state = BackdropState()

    func apply(_ next: BackdropState) {
        if next != state { state = next }
    }
}

struct BackdropView: View {
    @ObservedObject var model: BackdropModel

    var body: some View {
        let theme = model.state.theme
        let _ = Draws.count("backdrop")
        ZStack(alignment: .topLeading) {
            ForEach(model.state.shapes) { shape in
                piece(shape, theme)
                    .frame(width: shape.rect.width, height: shape.rect.height)
                    .offset(x: shape.rect.minX, y: shape.rect.minY)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .mask {
            Canvas { context, size in
                var path = Path(CGRect(origin: .zero, size: size))
                for hole in model.state.holes { path.addRect(hole) }
                context.fill(path, with: .color(.black), style: FillStyle(eoFill: true))
            }
        }
        .animation(Motion.spring, value: model.state)
    }

    @ViewBuilder private func piece(_ shape: BarShape, _ theme: Theme) -> some View {
        let theme = shape.solid ? theme.solid : theme
        switch shape.role {
        case .bar: Color(theme.barFill ?? RGBA(0, alpha: 0)).overlay(alignment: .bottom) { if theme.cut?.meter == .scale { BarRuler(theme: theme) } }
        case .menus: Island(theme: theme, fill: theme.menusFill, sides: shape.sides)
        case .items: Island(theme: theme, fill: theme.itemsFill, sides: shape.sides)
        }
    }
}
