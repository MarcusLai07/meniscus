// The cover over the Apple menu and the app's menus (docs/ENGINE.md 4.7). It draws the Apple logo,
// the first titles and the "⋯" button with the rest in the theme, on one piece; past that it looks
// like the bar. While the keyboard is in the bar (Control-F2) or a menu is open, it shows the
// highlighted title where the real one sits underneath (007 H).

import AppKit
import BarModel
import SwiftUI

/// How much of the app's menus shows on the bar.
enum AppMenus: String, CaseIterable {
    case button, first, all

    var name: String {
        switch self {
        case .button: "Only “⋯”"
        case .first: "Name and File"
        case .all: "All of Them"
        }
    }

    /// How many titles the cover draws; nil when there is none and the real ones show.
    var drawn: Int? {
        switch self {
        case .button: 0
        case .first: 2
        case .all: nil
        }
    }
}

struct CoverHighlight: Equatable {
    /// Nil for the Apple menu.
    var title: String?
    /// In the cover's own coordinates.
    var rect: CGRect
    /// The app's own name is bold on the real bar.
    var bold: Bool
}

/// Places are in the cover's own coordinates.
struct CoverState: Equatable {
    var theme: Theme = .classic
    var dimmed = false
    var open = false
    var apple: CGRect = .zero
    var titles: [BarTitle] = []
    var button: CGRect?
    /// What the logo and the titles are drawn on; nil on plain bar.
    var island: CGRect?
    var sides: Sides?
    var haze: [Haze]?
    var ruler: BarPlace?
    var highlight: CoverHighlight?
    /// For the right-click menu's checkmark.
    var menus = AppMenus.first
}

final class CoverModel: ObservableObject {
    @Published private(set) var state = CoverState()
    var open: () -> Void = {}
    /// Opens a real menu: the Apple menu is 0, the app's name 1.
    var press: (Int) -> Void = { _ in }
    var act: (PillAction) -> Void = { _ in }

    func apply(_ next: CoverState) {
        if next != state { state = next }
    }
}

struct CoverView: View {
    @ObservedObject var model: CoverModel

    var body: some View {
        let state = model.state, theme = state.theme
        let _ = Draws.count("menus")
        GeometryReader { proxy in
            let size = proxy.size
            ZStack(alignment: .topLeading) {
                stretch(state, size)
                if let place = state.ruler { BarRuler(place: place, theme: theme).frame(width: size.width, height: size.height, alignment: .bottomLeading) }
                if let island = state.island {
                    if stretches(state) { Island(theme: theme, fill: theme.menusFill, sides: state.sides).at(island) } else { Lid(theme: theme, fill: theme.menusFill, sides: state.sides).at(island) }
                }
                title(0, at: logo(state)) {
                    AppleLogo(theme: theme).legible(theme).accessibilityLabel("Apple menu")
                }
                ForEach(Array(state.titles.enumerated()), id: \.offset) { index, entry in
                    title(index + 1, at: row(entry.span.lowerBound, entry.span.upperBound, state)) {
                        let name = Text(entry.name).font(theme.font(13, index == 0 ? .bold : .regular)).lineLimit(1).fixedSize()
                        if index == 0, theme.cut?.meter == .field || theme.cut?.meter == .bar { name.frame(maxWidth: .infinity).barField(0, theme).padding(.horizontal, theme.cut?.meter == .bar ? 3 : 0) }
                        else { name.foregroundStyle(Color(theme.text)).legible(theme) }
                    }
                }
                if let frame = state.button { button(state, frame) }
                if let highlight = state.highlight {
                    Group {
                        if let title = highlight.title {
                            Text(title).font(theme.font(13, highlight.bold ? .bold : .regular)).lineLimit(1)
                        } else {
                            Image(systemName: "apple.logo").font(.system(size: 15, weight: .medium))
                        }
                    }
                    .foregroundStyle(Color(TitleLight.ink(theme)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(TitleLight(theme: theme))
                    .at(highlight.title == nil ? logo(state) : highlight.rect)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .clipped()
            .contentShape(Rectangle())
            .contextMenu { BarMenu(theme: theme, menus: state.menus, act: { model.act($0) }) }
        }
        .animation(Motion.spring, value: state)
    }

    /// Where only the logo is covered, its piece covers it, if it has one and the bar has no colour.
    private func stretches(_ state: CoverState) -> Bool { state.button != nil || state.island == nil || state.theme.barFill != nil }

    /// From under the piece to the cover's end, or all of it where the piece is see-through.
    @ViewBuilder private func stretch(_ state: CoverState, _ size: CGSize) -> some View {
        let start = state.theme.opaqueBar || state.theme.isClear ? 0 : max((state.island?.maxX ?? 0) - 14, 0)
        if stretches(state), size.width > start {
            Stretch(theme: state.theme, fades: .trailing, haze: state.haze?.map { $0.offsetBy(-start) }).contentShape(Rectangle()).onTapGesture { model.act(.nothing) }
                .at(CGRect(x: start, y: 0, width: size.width - start, height: size.height))
        }
    }

    private func row(_ lower: CGFloat, _ upper: CGFloat, _ state: CoverState) -> CGRect {
        CGRect(x: lower, y: state.apple.minY, width: upper - lower, height: state.apple.height)
    }

    /// In the middle between the piece's end and the app's name, where the real one is off centre.
    private func logo(_ state: CoverState) -> CGRect {
        row(state.island?.minX ?? state.apple.minX, state.apple.maxX, state)
    }

    private func title<Content: View>(_ index: Int, at frame: CGRect, @ViewBuilder _ label: () -> Content) -> some View {
        Button { model.press(index) } label: {
            label().opacity(model.state.dimmed ? 0.55 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .at(frame)
    }

    private func button(_ state: CoverState, _ frame: CGRect) -> some View {
        let theme = state.theme
        return Button { model.open() } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .bold)).legible(theme)
                .opacity(state.dimmed ? 0.55 : 1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: min(theme.radius, frame.height / 2), style: .continuous)
                        .fill(Color(theme.accent).opacity(state.open ? 0.35 : 0))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color(theme.text))
        .help("More app menus")
        .at(frame)
    }
}

extension View {
    /// At a place in a stack that starts at its top left.
    func at(_ frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height).offset(x: frame.minX, y: frame.minY)
    }
}

/// The right-click menu of the pill and the cover.
struct BarMenu: View {
    var theme: Theme
    var menus: AppMenus
    var act: (PillAction) -> Void
    @ObservedObject private var updates = Updates.shared

    init(theme: Theme, menus: AppMenus, act: @escaping (PillAction) -> Void) { (self.theme, self.menus, self.act) = (theme, menus, act) }

    /// Settings has every step between.
    static let opacities = [1, 0.8, 0.6, 0.4, 0.2, 0]
    /// System Settings › Accessibility › Reduce transparency wins over the opacity.
    static var staysSolid: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency }

    var body: some View {
        if let release = updates.state.offer {
            Button("Update to \(release.version.description) and Restart") { act(.update) }
            Divider()
        }
        Menu("Colours") {
            ForEach(Palette.all) { option in pick(option.name, chosen: option.id == theme.id) { act(.theme(option.id)) } }
            if theme.id == "custom" { pick("Custom", chosen: true) { act(.settings) } }
        }
        Menu("Bar Style") {
            ForEach(BarStyle.allCases, id: \.self) { option in pick(option.name, chosen: option == theme.style) { act(.style(option)) } }
        }
        Menu("Opacity") {
            ForEach(Self.opacities, id: \.self) { option in pick(option.formatted(.percent), chosen: option == theme.opacity) { act(.opacity(option)) } }
        }
        .disabled(Self.staysSolid)
        Menu("App Menus") {
            ForEach(AppMenus.allCases, id: \.self) { option in pick(option.name, chosen: option == menus) { act(.appMenus(option)) } }
        }
        Divider()
        Button("YouTube Music") { act(.music) }
        Button("Settings…") { act(.settings) }
        Button("Quit Meniscus") { act(.quit) }
    }

    private func pick(_ name: String, chosen: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { if chosen { Label(name, systemImage: "checkmark") } else { Text(name) } }
    }
}
