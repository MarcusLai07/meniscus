// The one shape every part of the bar is drawn with, so that a style looks the same on the menus,
// the icons, the status pill, the covers and the widgets.

import BarModel
import SwiftUI

struct Island: View {
    var theme: Theme
    /// The pieces' own colour unless given.
    var fill: RGBA?
    var radius: CGFloat?
    /// Less than one is glass with that much of the colour, for a piece on the desktop: what is behind it
    /// shows through.
    var opacity = 1.0

    var body: some View {
        GeometryReader { proxy in
            let radius = min(radius ?? theme.radius, proxy.size.height / 2)
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            ZStack {
                if opacity < 1 { Glass(radius: radius) }
                shape.fill(Color(fill ?? theme.pillFill).opacity(opacity))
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

/// macOS's own glass, or its blur before there was any. Drawn live by the window server: nothing is
/// captured. Solid when the person has asked macOS for less transparency.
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

extension UserDefaults {
    /// The look, as it is saved: `theme`, `barStyle`, and two colours for a look of one's own.
    var look: Look {
        get {
            var look = Look(palette: string(forKey: "theme") ?? "classic", style: string(forKey: "barStyle").flatMap(BarStyle.init))
            if let base = string(forKey: "customBase").flatMap(RGBA.init(hex:)) { look.base = base }
            if let accent = string(forKey: "customAccent").flatMap(RGBA.init(hex:)) { look.accent = accent }
            return look
        }
        set {
            set(newValue.palette, forKey: "theme")
            set(newValue.style?.rawValue, forKey: "barStyle")
            set(newValue.base.hex, forKey: "customBase")
            set(newValue.accent.hex, forKey: "customAccent")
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
        .padding(.horizontal, 5)
        .frame(height: 30)
        .background {
            if let fill = theme.barFill { Color(fill) } else {
                LinearGradient(colors: [Color(RGBA(0x3E6FB5)), Color(RGBA(0x6C8FC9))], startPoint: .leading, endPoint: .trailing)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .animation(Motion.spring, value: theme)
        .accessibilityHidden(true)
    }

    private func piece<Content: View>(_ fill: RGBA?, @ViewBuilder _ content: () -> Content) -> some View {
        content().padding(.horizontal, 9).frame(height: 24).background { if fill != nil { Island(theme: theme) } }
    }
}
