// The look as it is saved, and what shows it in Settings: the Apple logo in its colours and a small bar.

import BarModel
import SwiftUI

extension UserDefaults {
    static let usualOpacity = 0.4

    /// What everything is drawn with: the look, but solid where macOS is asked to reduce transparency.
    var theme: Theme {
        var look = look
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency { look.opacity = 1 }
        return look.theme
    }

    /// `MENISCUS_LOOK`, such as "liquid/ocean/0.4": a look for this run alone, which saves nothing. Test copies share their
    /// settings with the installed app, which may not know a new style yet.
    private static let trial = ProcessInfo.processInfo.environment["MENISCUS_LOOK"]

    private var isTrying: Bool { Self.trial != nil }

    /// The look, as it is saved: `theme`, `barStyle`, `opacity`, `textSize`, `textBold`, `levelColours`, and two colours for a look of one's own.
    var look: Look {
        get {
            var look = Look(palette: string(forKey: "theme") ?? "classic", style: string(forKey: "barStyle").flatMap(BarStyle.init(stored:)))
            if let base = string(forKey: "customBase").flatMap(RGBA.init(hex:)) { look.base = base }
            if let accent = string(forKey: "customAccent").flatMap(RGBA.init(hex:)) { look.accent = accent }
            // `timelineOpacity` was the Timeline's alone.
            look.opacity = ["opacity", "timelineOpacity"].lazy.compactMap { self.object(forKey: $0) as? Double }.first ?? Self.usualOpacity
            look.text = TextLook(size: string(forKey: "textSize").flatMap(TextLook.Size.init) ?? .large, isBold: object(forKey: "textBold") as? Bool ?? true)
            look.levels = object(forKey: "levelColours") as? Bool ?? true
            return Self.trial.flatMap { Look.trial($0, over: look) } ?? look
        }
        set {
            guard Self.trial == nil else { return }
            set(newValue.palette, forKey: "theme")
            set(newValue.style?.rawValue, forKey: "barStyle")
            set(newValue.base.hex, forKey: "customBase")
            set(newValue.accent.hex, forKey: "customAccent")
            set(newValue.opacity, forKey: "opacity")
            set(newValue.text.size.rawValue, forKey: "textSize")
            set(newValue.text.isBold, forKey: "textBold")
            set(newValue.levels, forKey: "levelColours")
        }
    }
}

extension UserDefaults {
    /// The switch to Liquid (docs/THEMES.md), once for each set of preferences: a first start begins with it, and an update
    /// changes to it in the colours and at the opacity there were. The clock's face goes along. Not while a look is tried out.
    func meetLiquid() {
        guard !isTrying, let met = Look.meeting(palette: string(forKey: "theme"), style: string(forKey: "barStyle"), met: bool(forKey: "metLiquid")) else { return }
        set(met.palette, forKey: "theme")
        set(met.style.rawValue, forKey: "barStyle")
        set(ClockFace.liquid.rawValue, forKey: "clockFace")
        set(true, forKey: "metLiquid")
    }
}

/// The Apple logo in the theme's accent.
struct AppleLogo: View {
    var theme: Theme
    var size: CGFloat = 15

    var body: some View {
        Image(systemName: "apple.logo").font(.system(size: size, weight: .medium))
            .foregroundStyle(Color(theme.accent))
    }
}

/// A small bar in a theme, for Settings.
struct BarPreview: View {
    var theme: Theme
    var menus = AppMenus.first
    /// How much of the desktop is seen under the bar. Then it is a small display, and not a line among others.
    var under: CGFloat = 0

    var body: some View {
        let round = under > 0
        HStack(spacing: 6) {
            piece(theme.menusFill, Sides(left: .wall(5), right: .flare)) {
                HStack(spacing: 10) {
                    AppleLogo(theme: theme, size: 12)
                    if menus != .button {
                        Text("Finder").font(theme.font(11, .bold)).padding(.horizontal, tabs ? 5 : 0).barField(0, theme)
                        Text("File")
                    }
                    if menus == .all { Text("Edit") } else { Image(systemName: "ellipsis").fontWeight(.bold) }
                }
            }
            Spacer(minLength: 0)
            piece(theme.itemsFill, Sides(left: .flare, right: .joined(3))) {
                HStack(spacing: 9) { ForEach(["wifi", "magnifyingglass", "speaker.wave.2.fill"], id: \.self) { Image(systemName: $0) } }
            }
            piece(theme.pillFill, Sides(left: .joined(3), right: .wall(5))) {
                HStack(spacing: 7) {
                    BatteryGlyph(sample: BatterySample(time: .now, percent: 80, watts: 0, charging: false, pluggedIn: false), theme: theme)
                    Text("Wed 10:09").font(theme.font(12, digits: true)).padding(.horizontal, tabs ? 5 : 0).barField(0, theme)
                    Image(systemName: "bell.fill").font(.system(size: 9)).foregroundStyle(Color(theme.secondaryText))
                }
            }
        }
        .font(theme.font(11))
        .foregroundStyle(Color(theme.text))
        .legible(theme)
        .padding(.horizontal, 5)
        .frame(height: 30)
        .background { if let fill = theme.barFill { Color(fill) } }
        .padding(.bottom, under)
        .background { LinearGradient(colors: [Color(RGBA(0x3E6FB5)), Color(RGBA(0x6C8FC9))], startPoint: .leading, endPoint: .trailing) }
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: round ? 10 : 8, bottomLeadingRadius: theme.corner(round ? 22 : 8), bottomTrailingRadius: theme.corner(round ? 22 : 8),
                                          topTrailingRadius: round ? 10 : 8, style: .continuous))
        .animation(Motion.spring, value: theme)
        .accessibilityHidden(true)
    }

    private var tabs: Bool { theme.cut?.meter == .field || theme.cut?.meter == .bar }

    private func piece<Content: View>(_ fill: RGBA?, _ sides: Sides, @ViewBuilder _ content: () -> Content) -> some View {
        content().padding(.horizontal, 9).frame(height: 24).background { if fill != nil { Island(theme: theme, sides: sides) } }
    }
}
