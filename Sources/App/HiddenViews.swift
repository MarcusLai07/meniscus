// Stage 2c and 2d (docs/ENGINE.md §6): the covers over hidden items and the reveal bar that
// opens below the bar to reach them.

import AppKit
import BarModel
import SwiftUI

// MARK: Covers over hidden items

struct HiddenCoverState: Equatable {
    var theme: Theme = .classic
    var dimmed = false
    /// The reveal bar is open on this display.
    var open = false
    var menus = AppMenus.first
    /// The arrow, and the pieces that reach into the cover, in its own coordinates.
    var handle: CGRect = .zero
    var pieces: [CGRect] = []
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
        Button { model.reveal() } label: {
            GeometryReader { proxy in
                ZStack(alignment: .topLeading) {
                    // Soft where it meets bare bar, not where a piece carries on. It ends under the arrow's
                    // piece: nearer to the icons that show, it would take on the dark behind them.
                    let end = theme.opaqueBar || theme.isClear ? nil : state.pieces.map(\.minX).filter { $0 > 0 }.max().map { $0 + min(theme.radius, 14) }
                    Stretch(theme: theme, fades: state.pieces.contains { $0.minX < 0 } ? [] : .leading)
                        .frame(width: min(end ?? proxy.size.width, proxy.size.width))
                    // The backdrop's pieces lie under the real icons, so the parts of them that reach in
                    // here are drawn again, at the same place.
                    ForEach(Array(state.pieces.enumerated()), id: \.offset) { _, piece in Island(theme: theme, fill: theme.itemsFill).at(piece) }
                    Image(systemName: "chevron.left").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(Color(state.open ? theme.accent : theme.isClear ? theme.text : theme.secondaryText)).legible(theme)
                        .opacity(state.handle.width == 0 ? 0 : state.dimmed ? 0.55 : 1)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .at(state.handle)
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                .clipped()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Hidden items")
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
    var picture: CGImage?
    var icon: NSImage?
    /// The item's width on the bar, which its picture keeps.
    var width: CGFloat
    /// A symbol instead of either.
    var symbol: String?
}

struct RevealView: View {
    static let padding: CGFloat = 6
    static let spacing: CGFloat = 2
    static let iconWidth: CGFloat = 30

    var theme: Theme
    var entries: [RevealEntry]
    var barHeight: CGFloat
    var press: (ItemID) -> Void

    static func size(_ entries: [RevealEntry], barHeight: CGFloat) -> CGSize {
        let widths = entries.map { $0.picture == nil ? iconWidth : $0.width }
        let width = widths.reduce(0, +) + spacing * CGFloat(max(entries.count - 1, 0)) + 2 * padding
        return CGSize(width: max(width, 44), height: barHeight + 2 * padding)
    }

    var body: some View {
        HStack(spacing: Self.spacing) {
            if entries.isEmpty {
                Text("Nothing hidden here").font(.system(size: 11)).foregroundStyle(Color(theme.secondaryText))
            }
            ForEach(entries) { entry in
                Button { press(entry.id) } label: { label(entry) }
                    .buttonStyle(RevealButtonStyle(theme: theme))
                    .help(entry.name)
            }
        }
        .padding(Self.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: min(theme.radius + 4, 14), style: .continuous).fill(Color(theme.panelFill)))
        .overlay(
            RoundedRectangle(cornerRadius: min(theme.radius + 4, 14), style: .continuous)
                .strokeBorder(Color(theme.pillStroke ?? RGBA(0xFFFFFF, alpha: 0.12)), lineWidth: 1)
        )
    }

    @ViewBuilder private func label(_ entry: RevealEntry) -> some View {
        if let picture = entry.picture {
            Image(decorative: picture, scale: CGFloat(picture.width) / max(entry.width, 1))
                .frame(width: entry.width, height: barHeight)
        } else if let icon = entry.icon {
            Image(nsImage: icon).resizable().interpolation(.high)
                .frame(width: 18, height: 18)
                .frame(width: Self.iconWidth, height: barHeight)
        } else {
            Image(systemName: entry.symbol ?? "questionmark.square.dashed")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color(theme.secondaryText))
                .frame(width: Self.iconWidth, height: barHeight)
        }
    }
}

struct RevealButtonStyle: ButtonStyle {
    var theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(Color(theme.accent).opacity(configuration.isPressed ? 0.35 : 0))
            )
            .contentShape(Rectangle())
    }
}

// MARK: The first widget: microphone and camera lights (stage 2e)

struct LightsState: Equatable {
    var theme: Theme = .classic
    var microphone = false
    var camera = false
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
    static let dot: CGFloat = 7
    static let spacing: CGFloat = 5
    static let padding: CGFloat = 8

    @ObservedObject var model: LightsModel

    static func width(_ state: LightsState) -> CGFloat {
        let count = CGFloat([state.microphone, state.camera].filter { $0 }.count)
        return count * dot + max(count - 1, 0) * spacing + 2 * padding
    }

    var body: some View {
        let state = model.state
        let theme = state.theme
        GeometryReader { proxy in
            HStack(spacing: Self.spacing) {
                if state.microphone { Circle().fill(Color(.sRGB, red: 1, green: 0.62, blue: 0.04)).frame(width: Self.dot, height: Self.dot) }
                if state.camera { Circle().fill(Color(.sRGB, red: 0.2, green: 0.84, blue: 0.29)).frame(width: Self.dot, height: Self.dot) }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .background(Island(theme: theme))
        }
        .animation(Motion.spring, value: state)
    }
}
