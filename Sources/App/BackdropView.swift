// The backdrop (docs/ENGINE.md 4.2): the theme's shapes, drawn at the menu bar's own level so
// the real items stay on top of them (research 004).

import BarModel
import SwiftUI

struct BackdropState: Equatable {
    var theme: Theme = .classic
    /// In the backdrop window's own coordinates (top-left origin).
    var shapes: [BarShape] = []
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
        ZStack(alignment: .topLeading) {
            ForEach(model.state.shapes) { shape in
                RoundedRectangle(cornerRadius: shape.role == .bar ? 0 : min(theme.radius, shape.rect.height / 2),
                                 style: .continuous)
                    .fill(Color(fill(shape.role, theme)))
                    .frame(width: shape.rect.width, height: shape.rect.height)
                    .offset(x: shape.rect.minX, y: shape.rect.minY)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(Motion.spring, value: model.state)
    }

    private func fill(_ role: BarShape.Role, _ theme: Theme) -> RGBA {
        switch role {
        case .bar: theme.barFill ?? RGBA(0, alpha: 0)
        case .menus: theme.menusFill ?? RGBA(0, alpha: 0)
        case .items: theme.itemsFill ?? RGBA(0, alpha: 0)
        }
    }
}
