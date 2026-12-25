// The parts the bar is made of (docs/THEMES.md): each is told what to show, and draws it as the theme's kit does. The
// views on the bar are put together from these, so that a theme looks the same on the menus, the icons, the status pill, the
// covers and the widgets.

import BarModel
import SwiftUI

/// A piece of the bar, behind what is on it.
struct Island: View {
    var theme: Theme
    /// The pieces' own colour unless given.
    var fill: RGBA?
    var radius: CGFloat?
    /// With macOS's glass behind it when it is see-through, for a piece on the desktop.
    var glass = false
    /// What is beside it on the bar; nil for a piece on its own, which is a box in every kit.
    var sides: Sides?

    var body: some View {
        let _ = Draws.count("piece")
        switch theme.kit {
        case .standard: box
        case .cut: cut
        case .liquid: if let sides { HangingPiece(theme: theme, fill: fill ?? theme.pillFill, sides: sides) } else { box }
        }
    }

    /// On a strip of its own colour it isn't there at all.
    private var cut: some View {
        GeometryReader { proxy in
            let radius = min(radius ?? theme.radius, proxy.size.height / 2), shape = Tablet(radius: radius)
            ZStack {
                if glass, theme.isClear { Glass(radius: radius) }
                Ground(theme: theme, shape: shape, fill: glass ? (fill ?? theme.pillFill).faded(theme.opacity) : theme.tint(fill ?? theme.pillFill), shadow: true)
                if let line = theme.edge.first { shape.strokeBorder(Color(line), lineWidth: 1) } else if glass, theme.cut?.line == 0 { shape.strokeBorder(Color(theme.text).opacity(0.14), lineWidth: 1) }
                // On the bar a thin line parts one from the next.
                if theme.cut?.meter == .rule, !glass { Color(theme.hair).frame(width: 1, height: 14).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
    }

    private var box: some View {
        GeometryReader { proxy in
            let radius = min(radius ?? theme.radius, proxy.size.height / 2), fill = fill ?? theme.pillFill
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack {
                if glass, theme.isClear { Glass(radius: radius) }
                shape.fill(Color(glass ? fill.faded(theme.opacity) : theme.tint(fill)))
                if let line = theme.edge.first {
                    shape.strokeBorder(Color(line), lineWidth: 1)
                }
            }
            .clipShape(shape)
        }
    }
}

/// A piece over real items, which must not show through it. The backdrop has a hole there.
struct Lid: View {
    var theme: Theme
    var fill: RGBA?
    var sides: Sides?
    /// A panel pours out of it; and it isn't see-through meanwhile, which it turns as the panel does (`PourModel.solid`). The glass
    /// stays, or what is under it would show as that changes.
    var pours = false, solid = false

    var body: some View {
        let _ = Draws.count("lid")
        switch theme.kit {
        case .standard: box
        case .cut: box
        case .liquid: if let sides { hanging(sides) } else { box }
        }
    }

    private func hanging(_ sides: Sides) -> some View {
        ZStack {
            if theme.isClear {
                // As far out as any side goes; the outline cuts it.
                Stretch(theme: theme).padding(EdgeInsets(top: -theme.inset, leading: -12, bottom: 0, trailing: -12)).clipShape(Hanging(sides: sides, top: theme.inset))
            }
            HangingPiece(theme: solid ? theme.solid : theme, fill: fill ?? theme.pillFill, sides: sides, pours: pours)
        }
    }

    private var box: some View {
        ZStack {
            if theme.isClear {
                if theme.barFill == nil {
                    Stretch(theme: theme).clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
                } else {
                    Stretch(theme: theme)
                }
            }
            Island(theme: theme, fill: fill)
        }
    }
}

/// A button that looks the same while it is pressed, for a cover.
struct StillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// A button on one of our pieces: lighter under the pointer, and more so while it is pressed.
struct HoverButtonStyle: ButtonStyle {
    var theme: Theme
    var radius: CGFloat?
    /// Kept free above and below.
    var inset: CGFloat = 0
    /// How far the button goes past its piece, up and down.
    var seat = Seat()
    /// For a button with a ground of its own: what is on it, whose colour then lies over the ground.
    var ink: RGBA?

    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, style: self) }

    private struct Label: View {
        var configuration: Configuration
        var style: HoverButtonStyle
        @State private var over = false

        var body: some View {
            Group {
                switch style.theme.kit {
                case .standard, .liquid, .cut:
                    configuration.label
                        .background(RoundedRectangle(cornerRadius: style.radius ?? min(style.theme.radius, 8), style: .continuous)
                            .fill(Color(style.theme.text).opacity(style.ink != nil ? 0 : configuration.isPressed ? 0.2 : over ? 0.1 : 0)).padding(.vertical, style.inset).inPiece(style.seat))
                        .tinted(configuration.isPressed ? 0.25 : over ? 0.15 : 0, style.theme)
                        .overlay {
                            if let ink = style.ink {
                                RoundedRectangle(cornerRadius: style.radius ?? 0, style: .continuous).fill(Color(ink)).opacity(configuration.isPressed ? 0.24 : over ? 0.12 : 0).allowsHitTesting(false)
                            }
                        }
                }
            }
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .animation(Motion.spring, value: over)
        }
    }
}

/// The charge, in a battery. No wider than 34, or the date has no room in the pill while the charger is in.
struct BatteryGlyph: View {
    static let body = CGSize(width: 25, height: 13)

    var sample: BatterySample?
    var theme: Theme

    var body: some View {
        let _ = Draws.count("battery")
        Group {
            switch theme.kit {
            case .standard: outline
            case .cut: CutBattery(sample: sample, theme: theme)
            case .liquid: LiquidBattery(sample: sample, theme: theme)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(sample.map { "Battery, \($0.percent) percent\($0.charging ? ", charging" : $0.pluggedIn ? ", plugged in" : "")" } ?? "Battery")
    }

    private var outline: some View {
        let size = Self.body, fill = fill, level = size.width * CGFloat(sample?.percent ?? 0) / 100
        return HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                // Deep enough a colour that one number reads on the full and the empty part alike.
                LinearGradient(colors: fill.map { Color($0).opacity(0.38) }, startPoint: .leading, endPoint: .trailing)
                    .frame(width: size.width).mask(alignment: .leading) { Rectangle().frame(width: level) }
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .strokeBorder(LinearGradient(colors: fill.map { Color($0) }, startPoint: .leading, endPoint: .trailing), lineWidth: 1)
                label
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            // Its tip: a bolt while it charges, a plug while the adapter runs the Mac.
            if let sample, sample.pluggedIn {
                Image(systemName: sample.charging ? "bolt.fill" : "powerplug.fill").font(.system(size: 8, weight: .bold)).foregroundStyle(Color(fill[1]))
                    .frame(width: 8)
            } else {
                Capsule().fill(Color(fill[1])).frame(width: 1.5, height: 4)
            }
        }
        .fixedSize()
    }

    private var label: some View {
        Text(sample.map { "\($0.percent)" } ?? "").font(theme.font(10, .bold, rounded: true, digits: true))
            .frame(width: Self.body.width, height: Self.body.height)
    }

    /// Green while it charges; else as good as the charge is, or the theme's neon until it is nearly empty.
    private var fill: [RGBA] {
        guard let sample else { return [theme.accent, theme.accent] }
        if sample.charging { return [RGBA(0x30D158), RGBA(0x7CF29A)] }
        if theme.levels { return Array(LevelColour.along(LevelScale.charge.strain(Double(sample.percent) / 100), fallsShort: true).suffix(2)) }
        return sample.percent <= 20 ? [RGBA(0xFF453A), RGBA(0xFF6B5E)] : [theme.glow[0], theme.glow[1]]
    }
}

/// Marks a button that joins a call, where there is no room for words.
struct CallMark: View {
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: mark(theme.onGlow, Neon.sweep(theme))
        case .liquid, .cut: mark(theme.onLiquid, theme.pour)
        }
    }

    private func mark(_ ink: RGBA, _ fill: LinearGradient) -> some View {
        Image(systemName: "video.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(ink))
            .frame(width: 22, height: 16).background(theme.tablet.fill(fill))
    }
}

/// The event the clock counts down to, in its calendar's colour.
struct CueMark: View {
    var theme: Theme
    var color: RGBA

    var body: some View {
        switch theme.kit {
        case .standard: Circle().fill(Color(color)).frame(width: 6, height: 6).shadow(color: Color(color).opacity(0.9), radius: 3)
        case .liquid, .cut: Bead(color: color, theme: theme).frame(width: 7, height: 10)
        }
    }
}

/// On the tile of the desktop that shows. It slides from one to the next.
struct DesktopLight: View {
    var theme: Theme
    /// The tiles' corners.
    var radius: CGFloat

    var body: some View {
        let _ = Draws.count("desktop light")
        switch theme.kit {
        case .standard: box
        case .liquid: LiquidLight(theme: theme)
        case .cut: CutLight(theme: theme, radius: radius)
        }
    }

    private var box: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return shape.fill(Color(theme.accent).opacity(0.6)).overlay(shape.strokeBorder(Color(theme.accent), lineWidth: 1))
    }
}

/// A cut style's light: filled where the style fills, and a line under it where it has lines.
struct CutLight: View {
    var theme: Theme
    var radius: CGFloat

    var body: some View {
        let shape = Tablet(radius: radius)
        switch theme.cut?.meter {
        case .scale, .rule: Color(theme.liquid[0]).frame(height: 3).frame(maxHeight: .infinity, alignment: .bottom)
        case .field, .bar: Ground(theme: theme, shape: shape, fill: theme.fields[0].fill, shadow: true)
        default: ZStack { shape.fill(Color(theme.liquid[0]).opacity(0.35)); shape.strokeBorder(Color(theme.liquid[0]), lineWidth: 1.5) }
        }
    }
}

/// Lights up a whole piece, behind what is on it.
struct PieceLight: View {
    var theme: Theme
    var sides: Sides?
    var strength: Double

    var body: some View {
        switch theme.kit {
        case .standard: box
        case .liquid, .cut: if let sides { Hanging(sides: sides, top: theme.inset).fill(Color(theme.accent).opacity(strength)) } else { box }
        }
    }

    private var box: some View {
        GeometryReader { proxy in
            RoundedRectangle(cornerRadius: min(theme.radius, proxy.size.height / 2), style: .continuous).fill(Color(theme.accent).opacity(strength))
        }
    }
}

/// How far the song is, behind what is on its piece. It takes a step every five seconds while it plays and can be seen.
struct SongLevel: View {
    var playback: Playback
    var seen: Bool
    var theme: Theme
    var sides: Sides?
    @Environment(\.moment) private var moment
    @Environment(\.isStandIn) private var isStandIn

    var body: some View {
        switch theme.kit {
        case .standard, .cut: EmptyView()
        case .liquid:
            if let sides, playback.song != nil {
                Group {
                    if playback.playing, !playback.ad, seen, !isStandIn, moment == nil {
                        TimelineView(.periodic(from: playback.at, by: 5)) { _ in foot(Date(), sides) }
                    } else {
                        foot(moment ?? Date(), sides)
                    }
                }
                .clipShape(Hanging(sides: sides, top: theme.inset))
            }
        }
    }

    private func foot(_ now: Date, _ sides: Sides) -> some View {
        let _ = Draws.count("song level")
        let joined = if case .joined = sides.left { true } else { false }
        return SongFoot(fraction: playback.fraction(now: now), startsRound: joined).fill(theme.pour)
    }
}

/// Behind the title of a menu that is open.
struct TitleLight: View {
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color(theme.accent))
        case .liquid, .cut: theme.tablet.fill(theme.pour).padding(.vertical, 3)
        }
    }

    static func ink(_ theme: Theme) -> RGBA {
        switch theme.kit {
        case .standard: theme.onAccent
        case .liquid, .cut: theme.onLiquid
        }
    }
}

/// On while something of the Mac is in use, in the colours of the system's own privacy dots.
struct PrivacyLamp: View {
    enum Kind { case microphone, camera }
    static let size: CGFloat = 7

    var kind: Kind
    var theme: Theme

    var body: some View {
        let _ = Draws.count("lamp")
        switch theme.kit {
        case .standard: Circle().fill(color).frame(width: Self.size, height: Self.size)
        // A little larger than its place: a drop is mostly tip.
        case .cut: theme.disc.fill(color).frame(width: Self.size, height: Self.size)
        case .liquid: Drop().fill(color).frame(width: 9, height: 13).frame(width: Self.size, height: Self.size)
        }
    }

    private var color: Color {
        switch kind {
        case .microphone: Color(.sRGB, red: 1, green: 0.62, blue: 0.04)
        case .camera: Color(.sRGB, red: 0.2, green: 0.84, blue: 0.29)
        }
    }
}

/// macOS's own glass, or its blur before there was any. Drawn live by the window server: nothing is
/// captured.
struct Glass: NSViewRepresentable {
    var radius: CGFloat

    func makeNSView(context: Context) -> NSView {
        let view: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.style = .clear
            view = glass
        } else {
            let blur = NSVisualEffectView()
            blur.material = .hudWindow
            blur.blendingMode = .behindWindow
            blur.state = .active
            view = blur
        }
        // Dark in light mode too, as every piece is.
        view.appearance = NSAppearance(named: .darkAqua)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView { glass.cornerRadius = radius }
    }
}

extension View {
    /// For text and marks on a piece, when the desktop shows through it.
    func legible(_ theme: Theme) -> some View { shadow(color: Color(theme.shade), radius: 1.5) }
}
