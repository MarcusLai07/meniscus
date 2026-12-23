// Settings › Widgets, "More widgets" (docs/WIDGETS.md): where each widget of the tray shows, and a page of its own for each.

import BarModel
import SwiftUI

struct TraySettings: View {
    @ObservedObject var center: WidgetCenter
    /// Whose own page is open.
    @Binding var chosen: WidgetKind?
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .standard:
            SettingsGroup(title: "More widgets", note: note, theme: theme) {
                ForEach(center.order) { kind in
                    LabeledContent(kind.title) {
                        HStack(spacing: 8) {
                            Picker("Show \(kind.title)", selection: place(kind)) { ForEach(Self.places, id: \.0) { Text($0.1).tag($0.0) } }.labelsHidden().fixedSize()
                            Button { chosen = kind } label: { Image(systemName: "ellipsis.circle") }.buttonStyle(.borderless).help("\(kind.title) options").accessibilityLabel("\(kind.title) options")
                        }
                    }
                }
                side
            }
        case .liquid, .cut:
            VStack(alignment: .leading, spacing: 10) {
                SettingsTitle(text: "More widgets", theme: theme).padding(.horizontal, 6).padding(.top, 6)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(center.order) { kind in cell(kind) }
                }
                SettingsNote(text: note, theme: theme).padding(.horizontal, 6)
                VStack { side }.padding(.horizontal, 18).padding(.vertical, 13).background(SettingsCard(theme: theme))
            }
        }
    }

    static let places: [(WidgetPlace, String)] = [(.off, "Off"), (.bar, "Menu bar"), (.dock, "Dock")]
    private var note: String {
        "Click a tile for its card. One that is off reads nothing." + (center.isDockOn ? "" : " Until the dock is on, those at the dock are on the bar.")
    }
    private func place(_ kind: WidgetKind) -> Binding<WidgetPlace> { Binding(get: { center.place(of: kind) }, set: { center.put(kind, $0) }) }

    private var side: some View {
        SettingsChoice(label: "Side of the dock", selection: Binding(get: { center.side }, set: { center.set(side: $0) }), options: [(.left, "Left"), (.right, "Right")], kind: .few, theme: theme)
    }

    private func cell(_ kind: WidgetKind) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { chosen = kind } label: {
                HStack(spacing: 11) {
                    TrayPicture(widget: center.widget(kind), theme: theme)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(kind.title).font(theme.font(14.5, .bold)).minimumScaleFactor(0.8)
                        Text(kind.line).font(theme.font(12, .medium)).foregroundStyle(Color(theme.quiet)).minimumScaleFactor(0.8)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Color(theme.quiet))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("\(kind.title) settings").accessibilityHint(kind.line)
            DockChoice(label: "Show \(kind.title)", selection: place(kind), options: Self.places, theme: theme)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
        .background(SettingsCard(theme: theme).opacity(center.place(of: kind) == .off ? 0.6 : 1))
    }
}

/// A widget's quiet tile, as it is at the dock.
private struct TrayPicture: View {
    @ObservedObject var widget: Widget
    var theme: Theme

    var body: some View {
        let look = TileLook(theme: theme, side: 42), shape = RoundedRectangle(cornerRadius: 10.5, style: .continuous)
        widget.tile(look).frame(width: look.side, height: look.side).background(shape.fill(Color(theme.text).opacity(0.07))).clipShape(shape).accessibilityHidden(true)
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
            HStack(spacing: 12) {
                SettingsButton(title: "‹ Widgets", theme: theme, action: back)
                SettingsTitle(text: kind.title, theme: theme)
                Spacer(minLength: 0)
            }
            SettingsGroup(title: "Where", note: widget.note.isEmpty ? nil : widget.note, theme: theme) {
                SettingsChoice(label: "Show \(kind.title)", selection: Binding(get: { center.place(of: kind) }, set: { center.put(kind, $0) }), options: TraySettings.places, kind: .card, theme: theme)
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
