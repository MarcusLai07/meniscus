// The parts of what opens over the player's site: the sound, and signing in (docs/THEMES.md). Each is drawn by the theme's kit,
// and is the same for VoiceOver in all of them.

import BarModel
import SwiftUI

extension Theme {
    /// What the sound and signing in are drawn with. Their words follow Text size as Liquid draws them; Classic keeps the
    /// sizes they had before it came. Bold text is for all of them.
    var overTheSite: Theme {
        switch kit {
        case .standard:
            var theme = self
            theme.textLook = TextLook(isBold: textLook.isBold)
            return theme
        case .liquid, .cut: return self
        }
    }
}

/// What is on it, from the top down.
struct PlayerPanel<Content: View>: View {
    var theme: Theme
    /// Between its lines and around them, as macOS's own look has them. Liquid has the same for every panel.
    var gap: CGFloat, edges: EdgeInsets
    @ViewBuilder var content: Content

    var body: some View {
        let (gap, edges) = room
        VStack(alignment: .leading, spacing: gap) {
            content
            Spacer(minLength: 0)
        }
        .font(theme.font(13))
        .foregroundStyle(Color(theme.text))
        .padding(edges)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PlayerBack(theme: theme))
    }

    private var room: (CGFloat, EdgeInsets) {
        switch theme.kit {
        case .standard: (gap, edges)
        case .liquid, .cut: (15, EdgeInsets(top: 12, leading: 20, bottom: 4, trailing: 20))
        }
    }
}

/// At the top, with the button that closes it.
struct PlayerTitle: View {
    var text: String
    /// What closing is called here.
    var close: String
    var theme: Theme
    var action: () -> Void

    var body: some View {
        HStack {
            switch theme.kit {
            case .standard: Text(text).font(theme.font(17, .semibold))
            case .liquid, .cut: Text(text).font(theme.font(17, .bold))
            }
            Spacer()
            Group {
                switch theme.kit {
                case .standard:
                    Button(action: action) { cross.font(.system(size: 12, weight: .medium)).frame(width: 28, height: 28).contentShape(Rectangle()) }
                        .buttonStyle(HoverButtonStyle(theme: theme))
                case .liquid, .cut:
                    Button(action: action) { cross.font(.system(size: 13, weight: .bold)).foregroundStyle(Color(theme.quiet)).frame(width: 28, height: 28).contentShape(Circle()) }
                        .buttonStyle(HoverButtonStyle(theme: theme, radius: 14))
                }
            }
            .accessibilityLabel(close)
        }
    }

    private var cross: Image { Image(systemName: "xmark") }
}

/// Between two groups of controls.
struct PlayerSeam: View {
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: Divider().overlay(Color(theme.text).opacity(0.1))
        case .liquid, .cut: theme.seam.frame(height: 1)
        }
    }
}

/// Words that do something, in a line of small ones.
struct PlayerLink: View {
    var text: String
    var theme: Theme
    var action: () -> Void

    var body: some View {
        switch theme.kit {
        case .standard: Button(text, action: action).buttonStyle(.plain).underline().foregroundStyle(Color(theme.secondaryText))
        case .liquid, .cut: Button(text, action: action).buttonStyle(.plain).underline().foregroundStyle(Color(theme.link))
        }
    }
}

// MARK: The sound

struct SoundSwitch: ToggleStyle {
    var theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        Group {
            switch theme.kit {
            case .standard:
                Button { configuration.isOn.toggle() } label: {
                    Capsule().fill(configuration.isOn ? Color(theme.accent) : Color(theme.text).opacity(0.18))
                        .frame(width: 36, height: 20)
                        .overlay(alignment: configuration.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .animation(Motion.spring, value: configuration.isOn)
            case .liquid, .cut: LiquidSwitch(theme: theme).makeBody(configuration: configuration)
            }
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// How loud it is: silent or not, as much as there is, and the figure.
struct SoundVolume: View {
    var value: Double
    var theme: Theme
    var set: (Double) -> Void
    var mute: () -> Void

    var body: some View {
        switch theme.kit {
        case .standard:
            HStack(spacing: 10) {
                Button(action: mute) { speaker.font(.system(size: 13)).frame(width: 24, height: 24).contentShape(Rectangle()) }
                    .buttonStyle(HoverButtonStyle(theme: theme))
                    .help(silence).accessibilityLabel(silence)
                bar
                Text(figure).font(theme.font(13, digits: true)).frame(width: 40, alignment: .trailing)
            }
        case .liquid, .cut:
            HStack(spacing: 10) {
                Button(action: mute) { speaker.font(.system(size: 14, weight: .semibold)).frame(width: 28, height: 28).contentShape(Circle()) }
                    .buttonStyle(HoverButtonStyle(theme: theme, radius: 14))
                    .help(silence).accessibilityLabel(silence)
                    // The speaker, not what lights up around it, stands under the title.
                    .padding(.leading, -5)
                bar
                Text(figure).font(theme.font(14, .bold, digits: true)).lineLimit(1).frame(width: 46, alignment: .trailing)
            }
        }
    }

    private var bar: some View {
        Group {
            switch theme.kit {
            case .standard: LevelBar(value: value, theme: theme, set: set)
            case .liquid, .cut: GeometryReader { LiquidSlider(value: Binding(get: { value }, set: set), width: $0.size.width, theme: theme) }.frame(height: LiquidSlider.height)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Volume")
        .accessibilityValue(figure)
        .accessibilityAdjustableAction { set(value + ($0 == .increment ? 0.05 : -0.05)) }
    }

    private var speaker: Image { Image(systemName: value == 0 ? "speaker.slash.fill" : "speaker.fill") }
    private var silence: String { value == 0 ? "Unmute" : "Mute" }
    private var figure: String { "\(Int((value * 100).rounded()))%" }
}

/// Drag or click anywhere along it.
private struct LevelBar: View {
    var value: Double
    var theme: Theme
    var set: (Double) -> Void

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color(theme.text).opacity(0.18)).frame(height: 4)
                Capsule().fill(Color(theme.accent)).frame(width: width * value, height: 4)
                Circle().fill(Color(theme.text)).frame(width: 12, height: 12).offset(x: (width - 12) * value)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { set(min(max(($0.location.x - 6) / max(width - 12, 1), 0), 1)) })
        }
        .frame(height: 20)
    }
}

struct EqualizerTitle: View {
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: Text("Equalizer").font(theme.font(14, .medium))
        case .liquid, .cut: Text("Equalizer").font(theme.font(15, .bold))
        }
    }
}

/// The ready-made ones, side by side.
struct EqualizerPresets: View {
    /// Nil for one of the person's own.
    var chosen: String?
    var theme: Theme
    var choose: (Equalizer.Preset) -> Void
    @Namespace private var space

    var body: some View {
        switch theme.kit {
        case .standard:
            HStack(spacing: 6) {
                ForEach(Equalizer.presets) { preset in
                    let isChosen = preset.name == chosen
                    button(preset) {
                        Text(preset.name).font(theme.font(12)).frame(maxWidth: .infinity).frame(height: 26)
                            .background(Capsule().fill(isChosen ? Color(theme.accent).opacity(0.35) : Color(theme.text).opacity(0.08)))
                            .contentShape(Capsule())
                    }
                }
            }
        case .liquid, .cut:
            LiquidRail(theme: theme) {
                ForEach(Equalizer.presets) { preset in
                    button(preset) { LiquidSegment(name: preset.name, chosen: preset.name == chosen, size: 12.5, height: 28, wide: true, theme: theme, space: space) }
                }
            }
            .animation(Motion.spring, value: chosen)
        }
    }

    private func button(_ preset: Equalizer.Preset, @ViewBuilder label: () -> some View) -> some View {
        Button { choose(preset) } label: { label() }
            .buttonStyle(.plain)
            .accessibilityAddTraits(preset.name == chosen ? .isSelected : [])
    }
}

/// How far each band is up or down.
struct EqualizerBands: View {
    var gains: [Double]
    var on: Bool
    /// Nothing is said under it.
    var last: Bool
    var theme: Theme
    var set: (Int, Double) -> Void

    var body: some View {
        switch theme.kit {
        case .standard:
            HStack(spacing: 0) {
                ForEach(gains.indices, id: \.self) { band in
                    BandBar(gain: gains[band], theme: theme, name: Self.name(band)) { set(band, $0) }
                        .modifier(Spoken(band: band, gain: gains[band], set: set))
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 138)
            .opacity(on ? 1 : 0.5)
        case .liquid, .cut:
            LiquidEqualizer(gains: gains, on: on, tall: last, theme: theme, set: set)
                .accessibilityHidden(true)
                // One of each band, as large as its tenth.
                .overlay {
                    HStack(spacing: 0) { ForEach(gains.indices, id: \.self) { Color.clear.modifier(Spoken(band: $0, gain: gains[$0], set: set)) } }
                        .allowsHitTesting(false)
                }
        }
    }

    static func name(_ band: Int) -> String {
        let hertz = Equalizer.bands[band]
        return hertz >= 1000 ? "\(Int(hertz / 1000))k" : "\(Int(hertz))"
    }

    /// What VoiceOver says of a band, and does with it.
    private struct Spoken: ViewModifier {
        var band: Int, gain: Double
        var set: (Int, Double) -> Void

        func body(content: Content) -> some View {
            content
                .accessibilityElement()
                .accessibilityLabel("\(EqualizerBands.name(band)) hertz")
                .accessibilityValue("\(String(format: "%+.1f", gain)) decibels")
                .accessibilityAdjustableAction { set(band, gain + ($0 == .increment ? 1 : -1)) }
        }
    }
}

/// One band. Double-click puts it back in the middle.
private struct BandBar: View {
    var gain: Double
    var theme: Theme
    var name: String
    var set: (Double) -> Void

    var body: some View {
        VStack(spacing: 4) {
            Text(gain == 0 ? "0" : String(format: "%+.0f", gain)).font(theme.font(10, digits: true)).foregroundStyle(Color(theme.secondaryText))
            GeometryReader { proxy in
                let height = proxy.size.height, middle = height / 2, y: CGFloat = middle - CGFloat(gain / Equalizer.limit) * (middle - 6)
                ZStack(alignment: .top) {
                    Capsule().fill(Color(theme.text).opacity(0.18)).frame(width: 4)
                    Capsule().fill(Color(theme.accent)).frame(width: 4, height: abs(y - middle)).offset(y: min(y, middle))
                    Circle().fill(Color(theme.text)).frame(width: 12, height: 12).offset(y: y - 6)
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2).onChanged { drag in
                    let gain = (middle - drag.location.y) / (height / 2 - 6) * Equalizer.limit
                    // Half steps, and the middle is easy to find again.
                    set(abs(gain) < 0.6 ? 0 : (gain * 2).rounded() / 2)
                })
                .onTapGesture(count: 2) { set(0) }
            }
            Text(name).font(theme.font(10)).foregroundStyle(Color(theme.secondaryText))
        }
    }
}

/// Something to know about the equalizer, under it.
struct SoundRemark: View {
    var text: String
    /// What opens the page of System Settings that helps.
    var settings: (() -> Void)?
    var theme: Theme

    var body: some View {
        let line = HStack(spacing: 8) {
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let settings { PlayerLink(text: "Open Settings", theme: theme, action: settings) }
        }
        switch theme.kit {
        case .standard: line.font(theme.font(11)).foregroundStyle(Color(theme.secondaryText))
        case .liquid, .cut: line.font(theme.font(12, .medium)).foregroundStyle(Color(theme.quiet))
        }
    }
}

// MARK: Signing in

/// What signing in says before there is something to choose.
struct SignInWords: View {
    var text: String
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: Text(text).foregroundStyle(Color(theme.secondaryText))
        case .liquid, .cut: Text(text).font(theme.font(13.5, .medium)).foregroundStyle(Color(theme.quiet)).lineSpacing(1.5).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The ways to sign in, under each other.
struct SignInWays<Rows: View>: View {
    var theme: Theme
    @ViewBuilder var rows: Rows

    var body: some View {
        switch theme.kit {
        case .standard: VStack(alignment: .leading, spacing: 12) { rows }
        case .liquid, .cut: VStack(alignment: .leading, spacing: 8) { rows }
        }
    }
}

struct SignInRow: View {
    var title: String
    /// The browser itself, rather than somebody signed in there.
    var elsewhere = false
    var theme: Theme
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            switch theme.kit {
            case .standard:
                HStack(spacing: 10) {
                    Image(systemName: elsewhere ? "arrow.up.forward.app" : "person.crop.circle").font(.system(size: 13)).frame(width: 18)
                    Text(title).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .background(RoundedRectangle(cornerRadius: min(theme.radius, 10), style: .continuous).fill(Color(theme.text).opacity(0.08)))
                .contentShape(Rectangle())
            case .liquid, .cut:
                let row = theme.block(20)
                HStack(spacing: 11) {
                    Image(systemName: elsewhere ? "arrow.up.forward" : "person.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(elsewhere ? theme.text : theme.onLiquid))
                        .frame(width: 28, height: 28)
                        .background { if elsewhere { theme.disc.fill(theme.vessel) } else { theme.disc.fill(theme.dip) } }
                    Text(title).font(theme.font(14.5, .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.leading, 8).padding(.trailing, 14)
                .frame(height: 44)
                .background(row.fill(theme.tray))
                .contentShape(row)
            }
        }
        .buttonStyle(.plain)
    }
}

/// What goes on, or what went wrong.
struct SignInRemark: View {
    var text: String
    /// Nil while something goes on.
    var symbol: String?
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard:
            if let symbol {
                Label { Text(text) } icon: { Image(systemName: symbol) }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small).tint(Color(theme.text))
                    Text(text)
                }
            }
        case .liquid, .cut:
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).accessibilityHidden(true)
                } else {
                    // macOS draws it light or dark, whatever the tint.
                    ProgressView().controlSize(.small).environment(\.colorScheme, theme.isDark ? .dark : .light)
                }
                Text(text).font(theme.font(13.5, .medium)).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
        }
    }
}
