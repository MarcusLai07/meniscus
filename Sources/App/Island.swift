// The one shape every part of the bar is drawn with, so that a style looks the same on the menus,
// the icons, the status pill, the covers and the widgets.

import BarModel
import SwiftUI

struct Island: View {
    var theme: Theme
    /// The pieces' own colour unless given.
    var fill: RGBA?
    var radius: CGFloat?
    /// With macOS's glass behind it when it is see-through, for a piece on the desktop.
    var glass = false

    var body: some View {
        GeometryReader { proxy in
            let radius = min(radius ?? theme.radius, proxy.size.height / 2), fill = fill ?? theme.pillFill
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack {
                if glass, theme.isClear { Glass(radius: radius) }
                shape.fill(Color(glass ? fill.faded(theme.opacity) : theme.tint(fill)))
                if theme.edge.count > 1 {
                    let sweep = LinearGradient(colors: theme.edge.map { Color($0) }, startPoint: .leading, endPoint: .trailing)
                    shape.strokeBorder(sweep, lineWidth: 2.5).blur(radius: 2.5).opacity(0.7)
                    shape.strokeBorder(sweep, lineWidth: 1.2)
                } else if let line = theme.edge.first {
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

    var body: some View {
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

/// A button on one of our pieces: lighter under the pointer, and more so while it is pressed.
struct HoverButtonStyle: ButtonStyle {
    var theme: Theme
    var radius: CGFloat?
    /// Kept free above and below.
    var inset: CGFloat = 0

    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, style: self) }

    private struct Label: View {
        var configuration: Configuration
        var style: HoverButtonStyle
        @State private var over = false

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: style.radius ?? min(style.theme.radius, 8), style: .continuous)
                    .fill(Color(style.theme.text).opacity(configuration.isPressed ? 0.2 : over ? 0.1 : 0)).padding(.vertical, style.inset))
                .contentShape(Rectangle())
                .onHover { over = $0 }
                .animation(Motion.spring, value: over)
        }
    }
}

/// macOS's own glass, or its blur before there was any. Drawn live by the window server: nothing is
/// captured.
private struct Glass: NSViewRepresentable {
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

extension UserDefaults {
    static let usualOpacity = 0.4

    /// What everything is drawn with: the look, but solid where macOS is asked to reduce transparency.
    var theme: Theme {
        var look = look
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency { look.opacity = 1 }
        return look.theme
    }

    /// The look, as it is saved: `theme`, `barStyle`, `opacity`, and two colours for a look of one's own.
    var look: Look {
        get {
            var look = Look(palette: string(forKey: "theme") ?? "classic", style: string(forKey: "barStyle").flatMap(BarStyle.init))
            if let base = string(forKey: "customBase").flatMap(RGBA.init(hex:)) { look.base = base }
            if let accent = string(forKey: "customAccent").flatMap(RGBA.init(hex:)) { look.accent = accent }
            // `timelineOpacity` was the Timeline's alone.
            look.opacity = ["opacity", "timelineOpacity"].lazy.compactMap { self.object(forKey: $0) as? Double }.first ?? Self.usualOpacity
            return look
        }
        set {
            set(newValue.palette, forKey: "theme")
            set(newValue.style?.rawValue, forKey: "barStyle")
            set(newValue.base.hex, forKey: "customBase")
            set(newValue.accent.hex, forKey: "customAccent")
            set(newValue.opacity, forKey: "opacity")
        }
    }
}

/// The Apple logo in the theme's accent, or its glow.
struct AppleLogo: View {
    var theme: Theme
    var size: CGFloat = 15

    var body: some View {
        Image(systemName: "apple.logo").font(.system(size: size, weight: .medium))
            .foregroundStyle(LinearGradient(colors: (theme.edge.count > 1 ? theme.edge : [theme.accent, theme.accent]).map { Color($0) },
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
    }
}

/// A small bar in a theme, for Settings.
struct BarPreview: View {
    var theme: Theme
    var menus = AppMenus.first

    var body: some View {
        HStack(spacing: 6) {
            piece(theme.menusFill) {
                HStack(spacing: 10) {
                    AppleLogo(theme: theme, size: 12)
                    if menus != .button {
                        Text("Finder").fontWeight(.bold)
                        Text("File")
                    }
                    if menus == .all { Text("Edit") } else { Image(systemName: "ellipsis").fontWeight(.bold) }
                }
            }
            Spacer(minLength: 0)
            piece(theme.itemsFill) {
                HStack(spacing: 9) { ForEach(["wifi", "magnifyingglass", "speaker.wave.2.fill"], id: \.self) { Image(systemName: $0) } }
            }
            piece(theme.pillFill) {
                HStack(spacing: 7) {
                    BatteryGlyph(sample: BatterySample(time: .now, percent: 80, watts: 0, charging: false, pluggedIn: false), theme: theme)
                    Text("Wed 10:09").font(.system(size: 12).monospacedDigit())
                    Image(systemName: "bell.fill").font(.system(size: 9)).foregroundStyle(Color(theme.secondaryText))
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(Color(theme.text))
        .legible(theme)
        .padding(.horizontal, 5)
        .frame(height: 30)
        .background {
            LinearGradient(colors: [Color(RGBA(0x3E6FB5)), Color(RGBA(0x6C8FC9))], startPoint: .leading, endPoint: .trailing)
            if let fill = theme.barFill { Color(fill) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(Motion.spring, value: theme)
        .accessibilityHidden(true)
    }

    private func piece<Content: View>(_ fill: RGBA?, @ViewBuilder _ content: () -> Content) -> some View {
        content().padding(.horizontal, 9).frame(height: 24).background { if fill != nil { Island(theme: theme) } }
    }
}
