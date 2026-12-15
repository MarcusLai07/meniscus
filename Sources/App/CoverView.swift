// The cover over the app menus (docs/ENGINE.md 4.7). It hides the app's titles, leaving the
// Apple menu, and holds the "⋯" button that opens them as a menu of our own. On a theme with
// an opaque bar it is plain bar; otherwise it is a pill like the status pill. While the
// keyboard is in the bar (Control-F2) or a menu is open, it shows the highlighted title
// where the real one sits underneath (007 H).

import BarModel
import SwiftUI

struct CoverHighlight: Equatable {
    var title: String
    /// In the cover's own coordinates.
    var rect: CGRect
    /// The app's own name is bold on the real bar.
    var bold: Bool
}

struct CoverState: Equatable {
    var theme: Theme = .classic
    var dimmed = false
    var open = false
    /// In the cover's own coordinates.
    var button: CGRect = .zero
    var highlight: CoverHighlight?
    /// For the right-click menu's checkmark.
    var collapsed = true
}

final class CoverModel: ObservableObject {
    @Published private(set) var state = CoverState()
    var open: () -> Void = {}
    var act: (PillAction) -> Void = { _ in }

    func apply(_ next: CoverState) {
        if next != state { state = next }
    }
}

struct CoverView: View {
    @ObservedObject var model: CoverModel

    var body: some View {
        let state = model.state
        let theme = state.theme
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                CoverBackground(theme: theme, height: proxy.size.height)
                    .contextMenu { BarMenu(theme: theme, collapsed: state.collapsed, act: { model.act($0) }) }
                button(state)
                if let highlight = state.highlight {
                    Text(highlight.title)
                        .font(.system(size: 13, weight: highlight.bold ? .bold : .regular))
                        .lineLimit(1)
                        .foregroundStyle(Color(theme.onAccent))
                        .frame(width: highlight.rect.width, height: highlight.rect.height)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(theme.accent)))
                        .offset(x: highlight.rect.minX, y: highlight.rect.minY)
                        .allowsHitTesting(false)
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
        }
        .animation(Motion.spring, value: state)
    }

    private func button(_ state: CoverState) -> some View {
        let theme = state.theme
        let frame = state.button
        // On plain bar the button is a shape of its own, like the menus' shape it replaces.
        let rest: RGBA = theme.opaqueBar ? (theme.menusFill ?? theme.pillFill) : RGBA(0, alpha: 0)
        return Button { model.open() } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold))
                .opacity(state.dimmed ? 0.55 : 1)
                .frame(width: frame.width, height: frame.height)
                .background(
                    RoundedRectangle(cornerRadius: min(theme.radius, frame.height / 2), style: .continuous)
                        .fill(state.open ? Color(theme.accent).opacity(0.35) : Color(rest))
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(theme.text))
        .help("App menus")
        .offset(x: frame.minX, y: frame.minY)
    }
}

/// The right-click menu of the pill and the cover.
struct BarMenu: View {
    var theme: Theme
    var collapsed: Bool
    var act: (PillAction) -> Void

    var body: some View {
        ForEach(Theme.all) { option in
            Button { act(.theme(option.id)) } label: {
                if option.id == theme.id { Label(option.name, systemImage: "checkmark") } else { Text(option.name) }
            }
        }
        Divider()
        Button { act(.collapseMenus(!collapsed)) } label: {
            if collapsed { Label("Collapse App Menus", systemImage: "checkmark") } else { Text("Collapse App Menus") }
        }
        Divider()
        Button("YouTube Music") { act(.music) }
        Button("Settings…") { act(.settings) }
        Button("Quit menubar-fluid") { act(.quit) }
    }
}
