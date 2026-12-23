// How Liquid draws controls (docs/THEMES.md): vessels for switches, a tube for a slider, choices that lie in liquid. The parts in
// `SettingsParts.swift` and `PlayerPanels.swift` choose these. In the place of each, VoiceOver is told of a control that says the
// same as the one in the other styles (`--panels` compares them).

import BarModel
import SwiftUI

extension Theme {
    /// What fills something small: the liquid's first half.
    var dip: LinearGradient { LinearGradient(colors: liquid.prefix(2).map { Color($0) }, startPoint: .leading, endPoint: .trailing) }
    /// Between the lines of a card.
    var seam: Color { Color(text).opacity(0.09) }
}

/// Takes the keyboard as macOS's own controls do, with a ring around it, and is moved with the arrows.
private struct Moved<Around: InsettableShape>: ViewModifier {
    var theme: Theme
    var around: Around
    var move: (MoveCommandDirection) -> Void
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable(interactions: .activate).focused($focused).focusEffectDisabled()
            .onMoveCommand(perform: move)
            .overlay { if focused { around.inset(by: -3).strokeBorder(Color(theme.focus), lineWidth: 2) } }
    }
}

extension View {
    /// As one of macOS's segmented controls is for VoiceOver: a group of buttons of which one is on.
    fileprivate func spoken<Value: Hashable>(_ label: String, _ selection: Binding<Value>, _ options: [(Value, String)]) -> some View {
        accessibilityRepresentation {
            Picker(label, selection: selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.radioGroup).labelsHidden()
        }
    }
}

/// What a few choices lie in, side by side.
struct LiquidRail<Choices: View>: View {
    var theme: Theme
    @ViewBuilder var choices: Choices

    var body: some View {
        if theme.cut != nil { HStack(spacing: theme.cut?.meter == .field ? 0 : 2) { choices }.modifier(CutRail(theme: theme)) }
        else { HStack(spacing: 2) { choices }.padding(3).background(Capsule().fill(Color(theme.text).opacity(0.08))) }
    }
}

/// One of them. The liquid that the chosen one lies in slides to the next.
struct LiquidSegment: View {
    var name: String
    var chosen: Bool
    var size: CGFloat, height: CGFloat
    /// As wide as the others, and all of them across the whole line.
    var wide: Bool
    var theme: Theme
    var space: Namespace.ID

    var body: some View {
        if theme.cut != nil { CutSegment(name: name, chosen: chosen, size: size, height: height, wide: wide, theme: theme) } else { drawn }
    }

    private var drawn: some View {
        Text(name).font(theme.font(size, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(Color(chosen ? theme.onLiquid : theme.quiet))
            .padding(.horizontal, wide ? 4 : 13)
            .frame(maxWidth: wide ? .infinity : nil).frame(height: height)
            .background { if chosen { Capsule().fill(theme.dip).matchedGeometryEffect(id: "chosen", in: space) } }
            .contentShape(Capsule())
    }
}

/// One of a few, side by side.
struct LiquidSegments<Value: Hashable>: View {
    var label: String
    @Binding var selection: Value
    var options: [(Value, String)]
    var size: CGFloat, height: CGFloat
    /// All as wide, across the whole line.
    var wide: Bool
    var theme: Theme
    @Namespace private var space

    var body: some View {
        LiquidRail(theme: theme) {
            ForEach(options, id: \.0) { value, name in
                LiquidSegment(name: name, chosen: value == selection, size: size, height: height, wide: wide, theme: theme, space: space)
                    .onTapGesture { selection = value }
            }
        }
        .fixedSize(horizontal: !wide, vertical: true)
        // Only here: what is chosen goes to the real bar in the same moment, where nothing should swim after it.
        .animation(Motion.spring, value: selection)
        .modifier(Moved(theme: theme, around: theme.tablet) { direction in
            let to = (options.firstIndex { $0.0 == selection } ?? 0) + (direction == .left || direction == .up ? -1 : 1)
            if options.indices.contains(to) { selection = options[to].0 }
        })
        .spoken(label, $selection, options)
    }
}

/// One of a few in a menu: macOS's own, opened by a button that looks as everything here does.
struct LiquidMenu<Value: Hashable>: View {
    var label: String
    @Binding var selection: Value
    var options: [(Value, String)]
    /// As wide as the others in its column, or as what is chosen.
    var width: CGFloat?
    /// What is chosen is nothing much, as "Off".
    var isQuiet = false
    var theme: Theme
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let chosen = options.first { $0.0 == selection }?.1 ?? ""
        // macOS's menu under a button of ours. Not its own button made nearly clear over it, as it was: at an opacity of 0.05
        // and less SwiftUI sent it no clicks, and the menu never opened (found 2026-12-20; at 0.2 it did).
        Menu {
            // Each with its tick. A picker in a menu comes between two lines.
            ForEach(options, id: \.0) { option in
                Toggle(option.1, isOn: Binding(get: { option.0 == selection }, set: { _ in selection = option.0 }))
            }
        } label: {
            HStack(spacing: 6) {
                Text(chosen).font(theme.font(13.5, .semibold)).lineLimit(1).minimumScaleFactor(width == nil ? 1 : 0.8)
                if width != nil { Spacer(minLength: 0) }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(Color(isQuiet ? theme.quiet : theme.text))
            .padding(.leading, 14).padding(.trailing, 11).frame(width: width, height: 32)
            .background { if theme.cut == nil { Capsule().fill(Color(theme.text).opacity(0.09)) } else { Ground(theme: theme, shape: theme.tablet, fill: theme.soft) } }
            .contentShape(theme.tablet)
        }
        .menuStyle(.button).buttonStyle(AsDrawn()).menuIndicator(.hidden)
        .focused($focused).focusEffectDisabled()
        .accessibilityRepresentation {
            Picker(label, selection: $selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.pickerStyle(.menu).labelsHidden()
        }
        .overlay { if focused { theme.tablet.inset(by: -3).strokeBorder(Color(theme.focus), lineWidth: 2) } }
        .compositingGroup().opacity(isEnabled ? 1 : 0.45)
        // A long name gives way.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Without the plain style's own dimming: what it is on dims itself.
private struct AsDrawn: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

/// A little vessel, full while it is on.
struct LiquidSwitch: ToggleStyle {
    var theme: Theme
    /// Nil for the liquid.
    var tint: RGBA?
    var small = false

    func makeBody(configuration: Configuration) -> some View {
        Vessel(isOn: configuration.$isOn, style: self)
    }

    private struct Vessel: View {
        @Binding var isOn: Bool
        var style: LiquidSwitch
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            let theme = style.theme, size = style.small ? CGSize(width: 36, height: 20) : CGSize(width: 42, height: 24)
            Button { isOn.toggle() } label: {
                if theme.cut != nil { CutSwitchFace(isOn: isOn, tint: style.tint, small: style.small, theme: theme).contentShape(Rectangle()) } else { ZStack(alignment: isOn ? .trailing : .leading) {
                    Capsule().fill(Color(theme.text).opacity(0.16))
                    Group { if let tint = style.tint { Color(tint) } else { theme.pour } }.mask(Filling(level: isOn ? 1 : 0))
                    Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 1, y: 0.5).padding(3)
                }
                .frame(width: size.width, height: size.height).clipShape(Capsule()).contentShape(Capsule()) }
            }
            .buttonStyle(.plain)
            .animation(Motion.spring, value: isOn)
            .compositingGroup().opacity(isEnabled ? 1 : 0.45)
        }
    }
}

/// A tube with a knob, from nothing to all.
struct LiquidSlider: View {
    static let height: CGFloat = 24

    @Binding var value: Double
    var width: CGFloat = 236
    var theme: Theme
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let knob = Self.height, way = width - knob, x = way * min(max(value, 0), 1)
        ZStack(alignment: .leading) {
            if theme.cut != nil { CutSliderFace(value: value, width: width, height: knob, theme: theme) } else {
                LiquidTube(level: (x + knob / 2) / width, theme: theme).frame(height: 14)
                Circle().fill(.white).shadow(color: .black.opacity(0.35), radius: 2, y: 1).frame(width: knob, height: knob).offset(x: x)
            }
        }
        .frame(width: width, height: knob)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { value = min(max(($0.location.x - knob / 2) / way, 0), 1) })
        .modifier(Moved(theme: theme, around: theme.tablet) { direction in
            // Up is more, as everywhere.
            value = min(max(value + (direction == .left || direction == .down ? -0.05 : 0.05), 0), 1)
        })
        .compositingGroup().opacity(isEnabled ? 1 : 0.45)
    }
}

/// A palette as a vessel of its liquid, in its own colour.
struct LiquidSwatch: View {
    var palette: Palette
    var chosen: Bool
    /// Of the window, not of what it shows.
    var theme: Theme

    var body: some View {
        let own = Theme(palette, style: theme.kit == .cut ? theme.style : .liquid)
        ZStack {
            if palette.id == "custom" {
                theme.disc.fill(Color(theme.text).opacity(0.1))
                Image(systemName: "eyedropper").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color(theme.text))
            } else {
                theme.disc.fill(Color(palette.base))
                theme.disc.fill(own.vessel)
                if theme.cut == nil { own.pour.mask(Level(level: 0.55, climb: 2)) } else { LinearGradient(colors: palette.glow.map { Color($0) }, startPoint: .leading, endPoint: .trailing).mask(Along(level: 0.55, upright: true)) }
                theme.disc.strokeBorder(Color(theme.text).opacity(0.25), lineWidth: 1)
            }
        }
        .clipShape(theme.disc).frame(width: 42, height: 42)
        .overlay { if chosen { theme.disc.inset(by: -5).strokeBorder(Color(theme.mark), lineWidth: 2) } }
        .padding(5).contentShape(theme.disc)
    }
}

/// A style at a glance: a bar with two pieces, as that style draws them in these colours.
struct StylePicture: View {
    var style: BarStyle
    var palette: Palette

    var body: some View {
        let theme = Theme(palette, style: style)
        Group { if theme.cut != nil { CutPicture(theme: theme) } else { pieces(theme) } }.accessibilityHidden(true)
    }

    private func pieces(_ theme: Theme) -> some View {
        let drawn = CGSize(width: 82, height: 40)
        return ZStack(alignment: .top) {
            Color(RGBA(0x5F7CA6))
            Color(theme.barFill ?? RGBA(0, alpha: 0)).frame(height: 21)
            HStack(spacing: 8) {
                piece(theme, theme.menusFill, 28)
                piece(theme, theme.itemsFill, 30)
            }
            .padding(.top, 3)
        }
        .frame(width: drawn.width, height: drawn.height, alignment: .top).clipped()
        .scaleEffect(114 / drawn.width).frame(width: 114, height: 56)
    }

    @ViewBuilder private func piece(_ theme: Theme, _ fill: RGBA?, _ width: CGFloat) -> some View {
        if let fill {
            Island(theme: theme, fill: fill, sides: Sides(left: .flare, right: .flare)).frame(width: width, height: 15)
        } else {
            Capsule().fill(Color(theme.text).opacity(0.6)).frame(width: width - 4, height: 3).frame(width: width, height: 15)
        }
    }
}

/// A cut style at a glance: its bar, and under it a time and a level as it shows them.
struct CutPicture: View {
    var theme: Theme

    var body: some View {
        let strip = theme.barFill != nil
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                bar(Text("Aa").font(theme.font(9.5, .bold)))
                Spacer()
                bar(CutMeter(level: 0.6, theme: theme).frame(width: 26, height: 6))
            }
            .padding(.horizontal, strip ? 9 : 5).frame(height: 18).background(Color(theme.barFill ?? RGBA(0, alpha: 0)))
            VStack(alignment: .leading, spacing: 3) {
                Figure(text: "10:09", size: 14, weight: .heavy, theme: theme)
                CutMeter(level: 0.7, theme: theme).frame(width: 46, height: 5)
            }
            .padding(.horizontal, 8).padding(.vertical, 5).background(Color(theme.panelFill)).clipShape(theme.block(9)).padding(.leading, 9).padding(.top, 5)
        }
        .foregroundStyle(Color(theme.text)).frame(width: 114, height: 56, alignment: .topLeading).background(Color(RGBA(0x5F7CA6)))
    }

    @ViewBuilder private func bar(_ content: some View) -> some View {
        if theme.barFill != nil { content } else { content.padding(.horizontal, 6).frame(height: 14).background(Island(theme: theme)) }
    }
}

/// The styles to choose from, four to a row.
struct LiquidStyles: View {
    private static let row = 4

    var label: String
    @Binding var style: BarStyle
    var palette: Palette
    var theme: Theme

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: Self.row), spacing: 14) {
            ForEach(BarStyle.allCases, id: \.self) { one in
                let chosen = one == style
                VStack(spacing: 8) {
                    StylePicture(style: one, palette: palette).clipShape(theme.block(15))
                        .overlay { if chosen { theme.block(19).inset(by: -4).strokeBorder(Color(theme.mark), lineWidth: 2) } }
                    Text(one.name).font(theme.font(12.5, .semibold)).foregroundStyle(Color(chosen ? theme.text : theme.quiet))
                }
                .contentShape(Rectangle()).onTapGesture { style = one }
            }
        }
        .padding(.top, 2)
        .modifier(Moved(theme: theme, around: theme.block(22)) { direction in
            let all = BarStyle.allCases, steps: [MoveCommandDirection: Int] = [.left: -1, .right: 1, .up: -Self.row, .down: Self.row]
            let to = (all.firstIndex(of: style) ?? 0) + (steps[direction] ?? 0)
            if all.indices.contains(to) { style = all[to] }
        })
        .spoken(label, $style, BarStyle.allCases.map { ($0, $0.name) })
    }
}
