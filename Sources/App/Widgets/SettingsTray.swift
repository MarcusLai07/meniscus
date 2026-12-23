// Settings › Widgets (docs/WIDGETS.md): every widget in a line of the same kind, and a page of its own for each.

import BarModel
import SwiftUI

/// What it is, whether it is on, and where it shows. A click on it opens its own page.
struct WidgetLine<Value: Hashable>: View {
    var entry: WidgetEntry
    @Binding var selection: Value
    var options: [(Value, String)]
    var isOn: Bool
    /// Said in place of its line, when it can't do what it is there for or isn't where it was put.
    var trouble: String?
    var theme: Theme
    var open: () -> Void

    var body: some View {
        switch theme.kit {
        case .standard:
            LabeledContent {
                HStack(spacing: 8) {
                    Picker("Show \(entry.title)", selection: $selection) { ForEach(options, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize()
                    chevron
                }
            } label: { name(.system(size: 13), .caption) }
        case .liquid, .cut:
            HStack(spacing: 8) {
                name(theme.font(14.5, .bold), theme.font(12, .medium))
                LiquidMenu(label: "Show \(entry.title)", selection: $selection, options: options, width: 148, isQuiet: !isOn, theme: theme)
                chevron
            }
        }
    }

    private func name(_ large: Font, _ small: Font) -> some View {
        Button(action: open) {
            HStack(spacing: 12) {
                icon
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.title).font(large).foregroundStyle(theme.kit == .standard ? AnyShapeStyle(.primary) : AnyShapeStyle(Color(theme.text)))
                    HStack(spacing: 4) {
                        if trouble != nil { Image(systemName: "exclamationmark.triangle").font(.system(size: 10, weight: .bold)).foregroundStyle(theme.kit == .standard ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(theme.mark))) }
                        Text(trouble ?? entry.line)
                    }
                    .font(small).foregroundStyle(theme.kit == .standard ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(trouble == nil ? theme.quiet : theme.text)))
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("\(entry.title) settings").accessibilityValue(trouble ?? "").accessibilityHint(entry.line)
    }

    /// Lit while the widget is on.
    private var icon: some View {
        Image(systemName: entry.symbol).font(.system(size: 15, weight: .semibold)).frame(width: 34, height: 34)
            .foregroundStyle(isOn ? AnyShapeStyle(Color(theme.kit == .standard ? theme.accent.ink : theme.onLiquid)) : theme.kit == .standard ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(theme.quiet)))
            .background {
                if let cut = theme.cut { Ground(theme: theme, shape: Tablet(radius: cut.control.map { min($0, 9) }), fill: isOn ? theme.liquid[0] : theme.soft) }
                else if !isOn { theme.block(9).fill(theme.kit == .standard ? Color.primary.opacity(0.08) : Color(theme.text).opacity(0.08)) }
                else if theme.kit == .standard { theme.block(9).fill(Color(theme.accent)) } else { theme.block(9).fill(theme.dip) }
            }
            .accessibilityHidden(true)
    }

    private var chevron: some View {
        // Only for the pointer: the name is the button for the keyboard and VoiceOver.
        Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.kit == .standard ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color(theme.quiet)))
            .frame(width: 18, height: 32).contentShape(Rectangle()).onTapGesture(perform: open)
            .help("\(entry.title) settings").accessibilityHidden(true)
    }
}

/// The line of one of the tray's.
struct TrayLine: View {
    @ObservedObject var center: WidgetCenter
    var kind: WidgetKind
    var theme: Theme
    var open: () -> Void

    var body: some View {
        WidgetLine(entry: .tray(kind), selection: Binding(get: { center.place(of: kind) }, set: { center.put(kind, $0) }), options: Self.places, isOn: center.place(of: kind) != .off,
                   trouble: center.place(of: kind) == .dock && !center.isDockOn ? Self.waits : nil, theme: theme, open: open)
    }

    static let waits = "Dock is off: on the bar"
    static let places: [(WidgetPlace, String)] = [(.off, "Off"), (.bar, "Menu bar"), (.dock, "Dock")]
}

/// Where the tray's tiles are, for all of them.
struct TraySide: View {
    @ObservedObject var center: WidgetCenter
    var theme: Theme

    var body: some View {
        SettingsGroup(title: "At the dock", note: "For the tiles of Your day and Your Mac." + (center.isDockOn ? "" : " Until the dock is on, they are on the menu bar."), theme: theme) {
            SettingsChoice(label: "Side of the dock", selection: Binding(get: { center.side }, set: { center.set(side: $0) }), options: [(.left, "Left"), (.right, "Right")], kind: .few, theme: theme)
        }
    }
}

/// The way back from a widget's own page, and whose it is.
struct WidgetPageTitle: View {
    var entry: WidgetEntry
    var theme: Theme
    var back: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            SettingsButton(title: "‹ Widgets", theme: theme, action: back)
            SettingsTitle(text: entry.title, theme: theme).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
    }
}

/// One widget's own page.
struct WidgetPage: View {
    @ObservedObject var center: WidgetCenter
    @ObservedObject var widget: Widget
    var theme: Theme
    var back: () -> Void

    var body: some View {
        let kind = widget.kind
        SettingsPageBody(theme: theme) {
            WidgetPageTitle(entry: .tray(kind), theme: theme, back: back)
            SettingsGroup(title: "Where", note: widget.note.isEmpty ? nil : widget.note, theme: theme) {
                SettingsChoice(label: "Show \(kind.title)", selection: Binding(get: { center.place(of: kind) }, set: { center.put(kind, $0) }), options: TrayLine.places, kind: .card, theme: theme)
                if let opensUp = widget.opensUp {
                    SettingsSwitch(label: opensUp, isOn: Binding(get: { !center.quiet.contains(kind) }, set: { center.set(kind, opensUp: $0) }), theme: theme)
                }
            }
            if !kind.faces.isEmpty {
                SettingsGroup(title: "On the tile", note: kind.faceNote, theme: theme) {
                    SettingsChoice(label: "Tile shows", selection: Binding(get: { widget.face }, set: { center.set(kind, face: $0) }), options: kind.faces.map { ($0.id, $0.name) }, theme: theme)
                }
            }
            if let lines = widget.settings(theme) { lines }
            if kind.showsDegrees {
                SettingsGroup(title: "Units", note: "For System, Weather and the battery. Automatic is as macOS is set.", theme: theme) {
                    SettingsChoice(label: "Temperature", selection: Binding(get: { center.degrees }, set: { center.set(degrees: $0) }), options: DegreeUnit.allCases.map { ($0, $0.name) }, kind: .few, theme: theme)
                }
            }
        }
    }
}
