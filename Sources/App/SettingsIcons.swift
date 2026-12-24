// The parts of the Icons page (docs/THEMES.md). In every kit its rows are macOS's list, so that dragging them, the keyboard and
// VoiceOver stay as they are.

import BarModel
import SwiftUI

struct SettingsIconList<Sections: View>: View {
    var theme: Theme
    @ViewBuilder var sections: Sections

    var body: some View {
        switch theme.kit {
        case .standard:
            List { sections }
                .listStyle(.inset)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .padding(.horizontal, 20).padding(.top, 8)
        case .liquid, .cut:
            List { sections }
                .listStyle(.plain).scrollContentBackground(.hidden)
                .environment(\.defaultMinListRowHeight, 20)
                .mask { SettingsFade(ends: [.top, .bottom]) }
        }
    }
}

/// The icons of one kind, under their title.
struct SettingsIconKind<Rows: View>: View {
    var title: String
    var theme: Theme
    @ViewBuilder var rows: Rows
    /// What macOS's list keeps free beside every row's content, though not beside its background.
    static var own: CGFloat { 8 }

    var body: some View {
        switch theme.kit {
        case .standard: Section { rows } header: { Text(title) }
        case .liquid, .cut:
            // A row as well: macOS keeps a section's title in sight, on a strip of its own colour.
            SettingsTitle(text: title, theme: theme).padding(.horizontal, 30 - Self.own).padding(.top, 13).padding(.bottom, 8)
                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear).moveDisabled(true)
            rows
        }
    }
}

extension View {
    /// A row of the list. Together the rows of a kind are one card.
    @ViewBuilder func settingsIconRow(first: Bool, last: Bool, theme: Theme) -> some View {
        switch theme.kit {
        case .standard: self
        case .liquid, .cut:
            let top: CGFloat = first ? theme.corner(24) : 0, foot: CGFloat = last ? theme.corner(24) : 0
            padding(.horizontal, 40 - SettingsIconKind<EmptyView>.own).padding(.top, first ? 6 : 0).padding(.bottom, last ? 6 : 0)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .leading)
                .listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
                .listRowBackground(
                    UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: foot, bottomTrailingRadius: foot, topTrailingRadius: top, style: .continuous)
                        .fill(theme.cut?.hasCards == false ? Color(theme.text).opacity(0.05) : theme.tray)
                        .overlay(alignment: .top) { if !first { theme.seam.frame(height: 1).padding(.leading, 66).padding(.trailing, 16) } }
                        .padding(.horizontal, 24)
                )
        }
    }
}

/// An icon with its name, whether it shows, and whether it can be moved.
struct SettingsIcon: View {
    var item: SettingsItem
    var theme: Theme
    var toggle: () -> Void

    var body: some View {
        let detail = item.noRoom ? "No room on the bar now" : item.onBar ? item.detail : "Not on the bar now"
        // Out of reach until it has room, so it can't be dragged meanwhile.
        let grips = !item.hidden && !item.noRoom
        switch theme.kit {
        case .standard:
            HStack(spacing: 10) {
                // One width for all, so that the names line up.
                picture(within: 46).frame(width: 46, height: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                }
                Spacer(minLength: 8)
                eye { $0.frame(width: 26, height: 22) }
                    .foregroundStyle(item.hidden ? .secondary : .primary)
                if grips { grip.foregroundStyle(.tertiary) }
            }
            .frame(height: 32)
        case .liquid, .cut:
            HStack(spacing: 12) {
                picture(within: 33).frame(width: 38, height: 26)
                    // The pictures are asked for in white.
                    .background(theme.tablet.fill(item.picture != nil && !theme.isDark ? Color.black.opacity(0.75) : Color(theme.text).opacity(0.08)))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.name).font(theme.font(14, .semibold)).foregroundStyle(Color(item.hidden ? theme.quiet : theme.text)).layoutPriority(1)
                    // Beside a long name there is still room to see that there is more.
                    if !detail.isEmpty { Text(detail).font(theme.font(12, .medium)).foregroundStyle(Color(theme.quiet)).frame(minWidth: 44, alignment: .leading) }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                eye { $0.font(.system(size: 14, weight: .semibold)).frame(width: 28, height: 26) }
                    .foregroundStyle(Color(item.hidden ? theme.quiet : theme.mark))
                Group { if grips { grip.foregroundStyle(Color(theme.quiet)) } else { Color.clear } }.frame(width: 16)
            }
            .frame(height: 38)
        }
    }

    private func eye(_ shape: (Image) -> some View) -> some View {
        Button(action: toggle) { shape(Image(systemName: item.hidden ? "eye.slash" : "eye")).contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .help(item.hidden ? "Show on the bar" : "Hide")
            .accessibilityLabel(item.hidden ? "Show \(item.name)" : "Hide \(item.name)")
    }

    @ViewBuilder private var grip: some View {
        if item.movable {
            Image(systemName: "line.3.horizontal").frame(width: 16).accessibilityHidden(true)
        } else {
            let reason = "Its app has several icons and no names for them, so this one stays where it is."
            Image(systemName: "pin").frame(width: 16).help(reason).accessibilityLabel(reason)
        }
    }

    @ViewBuilder private func picture(within width: CGFloat) -> some View {
        if let picture = item.picture {
            let scale = CGFloat(picture.width) / max(item.pictureWidth, 1)
            // A wide one is made to fit.
            let image = Image(decorative: picture, scale: max(scale, CGFloat(picture.width) / width))
            switch theme.kit {
            case .standard: image.background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75)))
            case .liquid, .cut: image
            }
        } else if let icon = item.icon {
            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
        } else {
            let symbol = Image(systemName: item.symbol ?? "menubar.rectangle").font(.system(size: 14))
            switch theme.kit {
            case .standard: symbol.foregroundStyle(.secondary)
            case .liquid, .cut: symbol.foregroundStyle(Color(theme.text))
            }
        }
    }
}

/// What stays under the list as it scrolls.
struct SettingsIconFoot<Lines: View>: View {
    var note: String
    var theme: Theme
    @ViewBuilder var lines: Lines

    var body: some View {
        switch theme.kit {
        case .standard:
            VStack(alignment: .leading, spacing: 8) {
                SettingsNote(text: note, theme: theme)
                lines
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        case .liquid, .cut:
            VStack(spacing: 8) {
                SettingsGroup(theme: theme) { lines }
                SettingsNote(text: note, theme: theme).padding(.horizontal, 6)
            }
            .padding(.horizontal, 24).padding(.top, 6).padding(.bottom, 20)
        }
    }
}

/// What scrolls away fades.
struct SettingsFade: View {
    var ends: Edge.Set

    var body: some View {
        VStack(spacing: 0) {
            if ends.contains(.top) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 12) }
            Color.black
            if ends.contains(.bottom) { LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 12) }
        }
    }
}
