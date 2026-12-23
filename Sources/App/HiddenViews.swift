// Stage 2c and 2d (docs/ENGINE.md §6): the covers over hidden items and the reveal bar that
// opens below the bar to reach them.

import AppKit
import BarModel
import Engine
import SwiftUI

// MARK: Covers over hidden items

struct HiddenCoverState: Equatable {
    var theme: Theme = .classic
    var dimmed = false
    /// The reveal bar is open on this display.
    var open = false
    /// Something is open under the bar, and a tooltip would lie on it.
    var busy = false
    var menus = AppMenus.first
    /// The arrow, and the pieces that reach into the cover, in its own coordinates.
    var handle: CGRect = .zero
    var haze: [Haze]?
    var ruler: BarPlace?
    var pieces: [BarShape] = []
}

final class HiddenCoverModel: ObservableObject {
    @Published private(set) var state = HiddenCoverState()
    var reveal: () -> Void = {}
    var act: (PillAction) -> Void = { _ in }

    func apply(_ next: HiddenCoverState) {
        if next != state { state = next }
    }
}

/// Looks like the bar with the icons gone, and a small arrow joined to the icons that show. A click
/// anywhere on it opens the reveal bar.
struct HiddenCoverView: View {
    @ObservedObject var model: HiddenCoverModel

    var body: some View {
        let state = model.state, theme = state.theme
        let _ = Draws.count("hidden icons")
        Button { model.reveal() } label: {
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    // Soft where it meets bare bar, not where a piece carries on. It ends under the arrow's
                    // piece: nearer to the icons that show, it would take on the dark behind them.
                    let end = theme.opaqueBar || theme.isClear ? nil : state.pieces.map(\.rect.minX).filter { $0 > 0 }.max().map { $0 + min(theme.radius, 14) }
                    Stretch(theme: theme, fades: state.pieces.contains { $0.rect.minX < 0 } ? [] : .leading, haze: state.haze)
                        .frame(width: min(end ?? proxy.size.width, proxy.size.width))
                    if let place = state.ruler { BarRuler(place: place, theme: theme).frame(width: proxy.size.width, height: proxy.size.height, alignment: .bottomLeading).clipped() }
                    // The backdrop's pieces lie under the real icons, so the parts of them that reach in
                    // here are drawn again, at the same place.
                    ForEach(Array(state.pieces.enumerated()), id: \.offset) { _, piece in Island(theme: piece.solid ? theme.solid : theme, fill: theme.itemsFill, sides: piece.sides).at(piece.rect) }
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(state.open ? theme.accent : theme.isClear ? theme.text : theme.secondaryText)).legible(theme)
                        .opacity(state.handle.width == 0 ? 0 : state.dimmed ? 0.55 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                        // Only here: the rest of the cover looks like empty bar.
                        .help(state.busy ? "" : "Hidden icons")
                        .at(state.handle)
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
            }
            .contentShape(Rectangle())
        }
        // Not the plain style: that fades a button while it is pressed, and the icons showed through (seen live 2026-12-17).
        .buttonStyle(StillButtonStyle())
        .accessibilityLabel("Hidden icons")
        .accessibilityValue(state.open ? "open" : "closed")
        .contextMenu { BarMenu(theme: theme, menus: state.menus, act: { model.act($0) }) }
        .animation(Motion.spring, value: state)
    }
}

// MARK: The reveal bar

/// One hidden item in the reveal bar: its picture when Screen Recording allows one, its
/// app's icon otherwise.
struct RevealEntry: Identifiable {
    var id: ItemID
    var name: String
    var picture: Capture.Glyph?
    var icon: NSImage?
    /// The item's width on the bar.
    var width: CGFloat
    /// A symbol instead of either.
    var symbol: String?
    /// Its picture is on its way: until then its place is kept, empty and as wide as an icon's, so nothing changes look when
    /// it comes, and the width hardly.
    var waiting = false
    /// Where pictures are the rule, an app's icon without one is grey, so it stands out less among them.
    var grey = false
}

struct RevealView: View {
    static let padding: CGFloat = 7
    static let spacing: CGFloat = 2
    /// Beside each icon, picture or symbol, so all are spaced alike.
    static let room: CGFloat = 7
    static let iconWidth: CGFloat = 20 + 2 * room
    private static let nothing = "Nothing hidden here"

    var theme: Theme
    var entries: [RevealEntry]
    var barHeight: CGFloat
    var press: (ItemID) -> Void

    static func size(_ entries: [RevealEntry], _ theme: Theme, barHeight: CGFloat) -> CGSize {
        let widths = entries.map { $0.picture.map { $0.width + 2 * room } ?? iconWidth }
        let width = widths.reduce(0, +) + spacing * CGFloat(max(entries.count - 1, 0)) + 2 * theme.panel.sides
        return CGSize(width: max(width, entries.isEmpty ? theme.width(of: nothing, 11) + 4 + 2 * theme.panel.sides : 44).rounded(.up), height: barHeight + 2 * padding)
    }

    var body: some View {
        HStack(spacing: Self.spacing) {
            if entries.isEmpty {
                Text(Self.nothing).font(theme.font(11)).foregroundStyle(Color(theme.secondaryText))
            }
            ForEach(entries) { entry in
                Button { press(entry.id) } label: { label(entry) }
                    .buttonStyle(HoverButtonStyle(theme: theme, radius: theme.panel.over))
                    .help(entry.name)
                    .accessibilityLabel(entry.name)
            }
        }
        .padding(.vertical, Self.padding).padding(.horizontal, theme.panel.sides)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panelBack(theme, glow: 3)
    }

    @ViewBuilder private func label(_ entry: RevealEntry) -> some View {
        if let picture = entry.picture {
            Image(decorative: picture.image, scale: CGFloat(picture.image.width) / max(picture.width, 1))
                .frame(width: picture.width + 2 * Self.room, height: barHeight)
        } else if entry.waiting {
            Color.clear.frame(width: Self.iconWidth, height: barHeight)
        } else if let icon = entry.icon {
            Image(nsImage: icon).resizable().interpolation(.high)
                .frame(width: 20, height: 20)
                .grayscale(entry.grey ? 1 : 0).opacity(entry.grey ? 0.8 : 1)
                .frame(width: Self.iconWidth, height: barHeight)
        } else {
            Image(systemName: entry.symbol ?? "questionmark.square.dashed")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Color(theme.text))
                .frame(width: Self.iconWidth, height: barHeight)
        }
    }
}

// MARK: The first widget: microphone and camera lights (stage 2e)

struct LightsState: Hashable {
    var theme: Theme = .classic
    var microphone = false
    var camera = false
    var seat = Seat()
}

final class LightsModel: ObservableObject {
    @Published private(set) var state = LightsState()

    func apply(_ next: LightsState) {
        if next != state { state = next }
    }
}

/// An orange dot while a microphone is in use and a green one while a camera is, like the
/// system's own privacy dots.
struct LightsView: View {
    static let spacing: CGFloat = 5
    static let padding: CGFloat = 8

    @ObservedObject var model: LightsModel

    static func width(_ state: LightsState) -> CGFloat {
        let count = CGFloat([state.microphone, state.camera].filter { $0 }.count)
        return count * PrivacyLamp.size + max(count - 1, 0) * spacing + 2 * padding
    }

    var body: some View {
        let state = model.state
        let theme = state.theme
        GeometryReader { proxy in
            HStack(spacing: Self.spacing) {
                if state.microphone { PrivacyLamp(kind: .microphone, theme: theme) }
                if state.camera { PrivacyLamp(kind: .camera, theme: theme) }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(Island(theme: theme, sides: state.seat.sides))
            .accessibilityElement()
            .accessibilityLabel(state.microphone && state.camera ? "Microphone and camera in use" : state.camera ? "Camera in use" : "Microphone in use")
        }
        .animation(Motion.spring, value: state)
        .seated(state.seat)
    }
}
