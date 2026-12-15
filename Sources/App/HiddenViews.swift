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
    var collapsed = true
}

final class HiddenCoverModel: ObservableObject {
    @Published private(set) var state = HiddenCoverState()
    var reveal: () -> Void = {}
    var act: (PillAction) -> Void = { _ in }

    func apply(_ next: HiddenCoverState) {
        if next != state { state = next }
    }
}

/// Plain bar on a theme with an opaque bar, so the gap reads as part of the theme; a pill
/// like the status pill otherwise. A small mark says something is tucked away there; a click
/// opens the reveal bar.
struct HiddenCoverView: View {
    @ObservedObject var model: HiddenCoverModel

    var body: some View {
        let state = model.state
        let theme = state.theme
        Button { model.reveal() } label: {
            GeometryReader { proxy in
                ZStack {
                    CoverBackground(theme: theme, height: proxy.size.height)
                    Image(systemName: state.open ? "chevron.compact.up" : "chevron.compact.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(state.open ? theme.accent : theme.secondaryText))
                        .opacity(state.dimmed ? 0.5 : 0.85)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Hidden items")
        .contextMenu { BarMenu(theme: theme, collapsed: state.collapsed, act: { model.act($0) }) }
        .animation(Motion.spring, value: state)
    }
}

/// The cover's look, shared with the menus cover.
struct CoverBackground: View {
    var theme: Theme
    var height: CGFloat

    var body: some View {
        if theme.opaqueBar, let fill = theme.barFill {
            Rectangle().fill(Color(fill))
        } else {
            let radius = min(theme.radius, height / 2)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color(theme.pillFill))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color(theme.pillStroke ?? RGBA(0, alpha: 0)), lineWidth: 1)
                )
        }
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
            Image(systemName: "questionmark.square.dashed")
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
            .background(
                RoundedRectangle(cornerRadius: min(theme.radius, proxy.size.height / 2), style: .continuous)
                    .fill(Color(theme.itemsFill ?? theme.pillFill))
            )
        }
        .animation(Motion.spring, value: state)
    }
}
