// The Windows widget's card and its lines in Settings (docs/widgets/windows.md). They only draw.

import AppKit
import BarModel
import Engine
import SwiftUI

/// A screen in small, with the part a layout takes filled.
struct LayoutGlyph: View {
    var layout: WindowLayout
    var theme: Theme

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .topLeading) {
                Color.clear
                ForEach(layout.others.indices, id: \.self) { block(layout.others[$0], in: proxy.size).fill(Color(theme.text).opacity(0.18)) }
                block(layout.part, in: proxy.size).fill(theme.filling)
            }
        }
        .accessibilityHidden(true)
    }

    private func block(_ part: CGRect, in size: CGSize) -> some Shape {
        let frame = CGRect(x: size.width * part.minX + 1, y: size.height * part.minY + 1,
                           width: max(size.width * part.width - 2, 1), height: max(size.height * part.height - 2, 1))
        return Path(roundedRect: frame, cornerRadius: min(4, size.height / 6), style: .continuous)
    }
}

struct WindowsCard: View {
    @ObservedObject var widget: WindowsWidget
    var theme: Theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.pool.gap) {
            if !widget.trusted {
                CardTitle("Windows", theme: theme)
                CardAsk(symbol: "lock", title: "Needs Accessibility", text: "To move windows and switch between them, allow Meniscus under Privacy & Security › Accessibility.",
                        button: "Open System Settings", theme: theme) {
                    widget.host.closeCard()
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(url) }
                }
            } else {
                if theme.cut == nil { tabs }
                if widget.page == .layouts { layouts } else { sets }
            }
        }
    }

    private var tabs: some View { DockChoice(label: "Show", selection: $widget.page, options: [(.layouts, "Layouts"), (.sets, "Saved sets")], theme: theme) }

    /// Under the heading in a cut style, where the heading is part of the panel's edge.
    @ViewBuilder private var under: some View { if theme.cut != nil { tabs } }

    private func words(_ text: String) -> some View {
        Text(text).font(theme.font(12, .medium)).foregroundStyle(Color(theme.secondaryText)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var said: some View {
        if let said = widget.said { CardNote(symbol: "info.circle", text: said, theme: theme) }
    }

    // MARK: Layouts

    @ViewBuilder private var layouts: some View {
        CardTitle("Windows", note: widget.target ?? "", isName: true, theme: theme)
        under
        let rows = stride(from: 0, to: WindowLayout.card.count, by: 3).map { Array(WindowLayout.card[$0 ..< $0 + 3]) }
        VStack(spacing: 8) {
            ForEach(rows.indices, id: \.self) { row in
                HStack(spacing: 8) { ForEach(rows[row], id: \.self) { cell($0) } }
            }
        }
        said
        words("For the window in front. Click again to put it back.")
        if widget.switcherOn, !widget.pictured {
            HStack(spacing: 8) {
                words("The switcher’s pictures need Screen Recording.")
                CardButton(title: "Allow…", theme: theme) {
                    widget.host.closeCard()
                    Capture.requestAccess()
                }
                .fixedSize()
            }
        }
    }

    private func cell(_ layout: WindowLayout) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.pool.radius, style: .continuous), lit = widget.lit == layout
        return Button { widget.put(layout) } label: {
            VStack(spacing: 7) {
                LayoutGlyph(layout: layout, theme: theme).frame(width: 62, height: 40)
                Text(layout.name).font(theme.font(11.5, .semibold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.vertical, 9).frame(maxWidth: .infinity)
            .background(shape.fill(theme.tray))
            .overlay { if lit { shape.strokeBorder(theme.filling, lineWidth: 2) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(layout.name).accessibilityAddTraits(lit ? .isSelected : [])
    }

    // MARK: Saved sets

    @ViewBuilder private var sets: some View {
        CardTitle(text: "Saved sets", theme: theme) {
            if widget.mayAdd, widget.naming == nil {
                CardIcon(symbol: "plus", name: "Save these windows as a set", theme: theme) {
                    widget.edit(nil)
                    widget.naming = ""
                }
            } else if !widget.mayAdd {
                Text("\(WindowSets.most) at most")
            }
        }
        under
        if widget.naming != nil {
            CardPool(theme: theme) {
                CardField(prompt: "Name this set", text: $widget.typed, theme: theme) { widget.save() }
                HStack(spacing: 8) {
                    CardButton(title: "Save", strong: true, theme: theme) { widget.save() }
                    CardButton(title: "Cancel", theme: theme) { widget.edit(nil) }
                }
            }
        }
        if widget.sets.isEmpty, widget.naming == nil { CardNote(symbol: "rectangle.3.group", text: "Press + to save where your windows are now.", theme: theme) }
        VStack(spacing: 6) {
            ForEach(widget.sets) { set in
                if widget.editing == set.id { editor } else { row(set) }
            }
        }
        said
        words("Only apps that are open are moved.")
    }

    private func row(_ set: WindowSet) -> some View {
        let count = set.windows.count
        return HStack(spacing: 10) {
            SetPicture(places: set.windows, theme: theme).frame(width: 46, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(set.name).font(theme.font(13, .bold)).lineLimit(1)
                Text(count == 1 ? "1 window" : "\(count) windows").font(theme.font(11, .medium)).foregroundStyle(Color(theme.secondaryText))
            }
            Spacer(minLength: 0)
            CardIcon(symbol: "ellipsis", name: "Rename or delete \(set.name)", size: 26, theme: theme) { widget.edit(set) }
            CardButton(title: "Set", theme: theme) { widget.restore(set) }.fixedSize()
        }
        .padding(.horizontal, 10).frame(height: 46)
        .background(CardGround(theme: theme, radius: theme.pool.radius))
    }

    private var editor: some View {
        CardPool(theme: theme) {
            CardField(prompt: "Name", text: $widget.typed, theme: theme) { widget.rename() }
            HStack(spacing: 8) {
                CardButton(title: "Rename", strong: true, theme: theme) { widget.rename() }
                CardButton(title: "Delete", symbol: "trash", theme: theme) { widget.delete() }
                CardButton(title: "Cancel", theme: theme) { widget.edit(nil) }
            }
        }
    }
}

/// Where a set's windows stand on the main screen, or on the only one it has.
private struct SetPicture: View {
    var places: [WindowSet.Place]
    var theme: Theme

    var body: some View {
        let first = places.map(\.screen).min() ?? 0, shown = places.filter { $0.screen == first }
        GeometryReader { proxy in
            let colours = theme.liquid
            ZStack(alignment: .topLeading) {
                Color.clear
                // The front one is drawn last.
                ForEach(shown.indices.reversed(), id: \.self) { index in
                    let place = shown[index]
                    RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Color(colours[index % colours.count]))
                        .frame(width: max(proxy.size.width * min(place.width, 1) - 2, 3), height: max(proxy.size.height * min(place.height, 1) - 2, 3))
                        .offset(x: proxy.size.width * min(max(place.x, 0), 0.9) + 1, y: proxy.size.height * min(max(place.y, 0), 0.9) + 1)
                }
            }
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

// MARK: Settings

struct WindowsSettings: View {
    @ObservedObject var widget: WindowsWidget
    var theme: Theme

    var body: some View {
        SettingsGroup(title: "Switcher", note: "Hold ⌥ and press Tab. It takes ⌥Tab from every other app.", theme: theme) {
            SettingsSwitch(label: "Switch windows with ⌥Tab", isOn: Binding(get: { widget.switcherOn }, set: { widget.set(switcher: $0) }), theme: theme)
            SettingsSwitch(label: "Minimised windows and hidden apps, last", isOn: Binding(get: { widget.showsAway }, set: { widget.set(showsAway: $0) }), theme: theme)
            if widget.switcherRefused { SettingsAlert(text: "⌥Tab couldn’t be taken: another app holds it.", theme: theme) }
        }
        SettingsGroup(title: "Layouts", theme: theme) {
            SettingsChoice(label: "Gap between windows", selection: Binding(get: { widget.gap }, set: { widget.set(gap: $0) }), options: WindowGap.allCases.map { ($0, $0.name) }, kind: .few, theme: theme)
        }
        SettingsGroup(title: "Drag to an edge", note: "Drag a window by its title bar to an edge or corner of the screen.", theme: theme) {
            SettingsSwitch(label: "Put a window where you drag it", isOn: Binding(get: { widget.dragOn }, set: { widget.set(drag: $0) }), theme: theme)
            if widget.systemTiles {
                SettingsAlert(text: "macOS does this too. Turn off “Drag windows to screen edges” in System Settings › Desktop & Dock, or both will act.", theme: theme)
            }
        }
        .onAppear { widget.look() }
    }
}
