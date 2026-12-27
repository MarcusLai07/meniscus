// What the pages of Settings are made of (docs/THEMES.md): a page, its groups, and the lines, switches and choices in them.
// They are drawn in Liquid whatever the bar's style is, except for the alert, which the widgets' cards show too.

import BarModel
import SwiftUI

/// Everything in the window, on what the window is made of.
struct SettingsBack<Content: View>: View {
    var theme: Theme
    @ViewBuilder var content: Content

    var body: some View {
        content
            .foregroundStyle(Color(theme.text)).tint(Color(theme.accent))
            .background(Color(theme.panelFill))
            // For what macOS draws itself, as a menu or a colour's well.
            .environment(\.colorScheme, .dark)
    }
}

extension Theme {
    /// Its words are light.
    var isDark: Bool { panelFill.ink == RGBA(0xFFFFFF) }
}

/// Everything below a page's tabs, as high as it needs: it scrolls.
struct SettingsPageBody<Groups: View>: View {
    var theme: Theme
    @ViewBuilder var groups: Groups

    var body: some View {
        ScrollView {
            VStack(spacing: 15) { groups }.padding(.horizontal, 24).padding(.top, 15).padding(.bottom, 24)
        }
        // What scrolls away under the tabs fades.
        .mask { SettingsFade(ends: .top) }
    }
}

/// Lines that belong together, under their title and over a note.
struct SettingsGroup<Lines: View, Trailing: View>: View {
    var title: String?
    var note: String?
    /// Many of a kind, which need less room and nothing between them.
    var dense: Bool
    var theme: Theme
    var lines: Lines
    /// At the end of the title's line.
    var trailing: Trailing

    init(title: String? = nil, note: String? = nil, dense: Bool = false, theme: Theme, @ViewBuilder lines: () -> Lines, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) {
        (self.title, self.note, self.dense, self.theme, self.lines, self.trailing) = (title, note, dense, theme, lines(), trailing())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                HStack {
                    SettingsTitle(text: title, theme: theme)
                    Spacer(minLength: 8)
                    trailing
                }
                .padding(.horizontal, 6)
            }
            Group(subviews: lines) { all in
                if !all.isEmpty {
                    VStack(alignment: .leading, spacing: dense ? 6 : 11) {
                        ForEach(all) { line in
                            if !dense, line.id != all.first?.id { theme.seam.frame(height: 1) }
                            line
                        }
                        // Without a title it is about the one line there is.
                        if title == nil, let note { SettingsNote(text: note, theme: theme).padding(.top, -7).padding(.trailing, 70) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18).padding(.vertical, dense ? 10 : 13)
                    .background(SettingsCard(theme: theme))
                }
            }
            if title != nil, let note { SettingsNote(text: note, theme: theme).padding(.horizontal, 6) }
        }
    }
}

/// What the lines of a group lie on.
struct SettingsCard: View {
    var theme: Theme

    var body: some View {
        RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.tray)
    }
}

/// Over a group.
struct SettingsTitle: View {
    var text: String
    var theme: Theme

    var body: some View {
        Text(text).font(theme.font(15.5, .bold)).frame(minHeight: 20).accessibilityAddTraits(.isHeader)
    }
}

/// Under a group.
struct SettingsNote: View {
    var text: String
    var theme: Theme

    var body: some View {
        Text(text).font(theme.font(12.5, .medium)).foregroundStyle(Color(theme.quiet)).lineSpacing(1.5)
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A line that only says something.
struct SettingsRemark: View {
    var text: String
    var theme: Theme

    var body: some View {
        Text(text).font(theme.font(13.5, .medium)).foregroundStyle(Color(theme.quiet)).fixedSize(horizontal: false, vertical: true)
    }
}

/// Words of their own in a line.
struct SettingsWords: View {
    var text: String
    var theme: Theme

    var body: some View {
        Text(text).font(theme.font(13.5, .medium)).fixedSize(horizontal: false, vertical: true)
    }
}

/// A label, and at the end of its line what goes with it.
struct SettingsLine<Control: View>: View {
    var label: String
    var theme: Theme
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 10) {
            Text(label).font(theme.font(14.5, .semibold)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 6)
            control
        }
        .frame(minHeight: 26)
    }
}

struct SettingsSwitch: View {
    var label: String
    @Binding var isOn: Bool
    /// Of what it switches, shown before the label.
    var tint: RGBA?
    /// On its own in a title's line. The label is for VoiceOver then.
    var small = false
    var theme: Theme

    var body: some View {
        let vessel = Toggle(label, isOn: $isOn).toggleStyle(LiquidSwitch(theme: theme, tint: tint, small: small || tint != nil))
        HStack(spacing: 10) {
            if !small {
                if let tint { Bead(color: tint, theme: theme).frame(width: 11, height: 15).opacity(isOn ? 1 : 0.45) }
                Text(label).font(theme.font(tint == nil ? 14.5 : 14, .semibold)).foregroundStyle(Color(tint == nil || isOn ? theme.text : theme.quiet))
                    .lineLimit(tint == nil ? nil : 1).fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
                Spacer(minLength: 6)
            }
            // Told of where it is drawn, not beside its label.
            vessel.accessibilityRepresentation { Toggle(label, isOn: $isOn).toggleStyle(.switch).labelsHidden().accessibilityLabel(label) }
        }
        .frame(minHeight: small ? nil : 26)
    }
}

/// From nothing to all, with the percentage beside it, or what `text` makes of it.
struct SettingsSlider: View {
    var label: String
    @Binding var value: Double
    var text: (Double) -> String = { $0.formatted(.percent.precision(.fractionLength(0))) }
    var theme: Theme

    var body: some View {
        let percent = text(value)
        SettingsLine(label: label, theme: theme) {
            LiquidSlider(value: $value, theme: theme)
                .accessibilityRepresentation {
                    Slider(value: $value, in: 0 ... 1).labelsHidden().accessibilityLabel(label).accessibilityValue(percent)
                }
            Text(percent).font(theme.font(14, .semibold, digits: true)).frame(width: 46, alignment: .trailing)
        }
    }
}

struct SettingsChoice<Value: Hashable>: View {
    enum Kind {
        /// Side by side across the whole line. The label is for VoiceOver.
        case tabs
        /// Side by side, after the label.
        case few
        case menu
        /// Side by side on a widget's card, under its words. The label is for VoiceOver.
        case card
    }

    var label: String
    @Binding var selection: Value
    var options: [(Value, String)]
    var kind = Kind.menu
    var theme: Theme

    var body: some View {
        switch kind {
        case .tabs: LiquidSegments(label: label, selection: $selection, options: options, size: 14, height: 32, wide: true, theme: theme)
        case .few:
            SettingsLine(label: label, theme: theme) { LiquidSegments(label: label, selection: $selection, options: options, size: 13, height: 26, wide: false, theme: theme) }
        case .card: LiquidSegments(label: label, selection: $selection, options: options, size: 13, height: 30, wide: true, theme: theme)
        case .menu:
            SettingsLine(label: label, theme: theme) { LiquidMenu(label: label, selection: $selection, options: options, theme: theme) }
        }
    }
}

/// One of the clock's faces, with its name under it.
struct SettingsFace: View {
    var face: ClockFace
    var chosen: Bool
    /// The bar's: the first face is the style's own.
    var style: BarStyle
    var theme: Theme

    var body: some View {
        let shape = theme.block(18), own = Theme(.named(theme.id), style: style)
        VStack(spacing: 6) {
            AnalogClock(theme: own, face: face, date: Self.sample).frame(width: 62, height: 62)
            Text(face.name(in: own)).font(theme.font(12.5, .semibold)).foregroundStyle(Color(chosen ? theme.text : theme.quiet))
        }
        .frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 9)
        .background { if chosen { shape.fill(Color(theme.text).opacity(0.08)) } }
        .overlay { if chosen { shape.strokeBorder(Color(theme.mark), lineWidth: 2) } }
        .contentShape(Rectangle())
        .padding(.vertical, -4)
    }

    /// Nine minutes past ten, as in a shop window.
    private static let sample = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 10, minute: 9, second: 36)) ?? Date()
}

struct SettingsColour: View {
    var label: String
    @Binding var colour: Color
    var theme: Theme

    var body: some View {
        let well = ColorPicker(label, selection: $colour, supportsOpacity: false)
        HStack(spacing: 10) {
            Text(label).font(theme.font(14.5, .semibold)).accessibilityHidden(true)
            Spacer(minLength: 6)
            well.labelsHidden()
        }
    }
}

struct SettingsButton: View {
    var title: String
    /// What the page is there for just now.
    var strong = false
    var theme: Theme
    var action: () -> Void

    var body: some View {
        LiquidButton(title: title, height: strong ? 36 : 30, full: strong, theme: theme, action: action)
    }
}

/// What is in the way, or went wrong.
struct SettingsAlert: View {
    var text: String
    var symbol = "exclamationmark.triangle"
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard: Label(text, systemImage: symbol).fixedSize(horizontal: false, vertical: true)
        case .liquid, .cut:
            Label {
                Text(text).font(theme.font(13.5, .medium))
            } icon: {
                Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color(theme.mark))
            }
            .foregroundStyle(Color(theme.text)).fixedSize(horizontal: false, vertical: true)
        }
    }
}
