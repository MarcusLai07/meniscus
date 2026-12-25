// Settings › Dock (docs/DOCK.md, "Settings › Dock"): the switch, the size, which way it hides, the hotkey, the notices, and copying
// the macOS Dock's apps again.

import AppKit
import BarModel
import SwiftUI

struct SettingsDock: Equatable {
    var on = false
    /// The icons' size, in points.
    var size: Double = Double(Dock.startSize)
    var hides = false
    /// Hidden, it comes up for something that waits.
    var comesUp = true
    var notices = NoticeChoice()
    var hotkey = DockHotkey.start
    /// Waiting for a key to be pressed.
    var recording = false
    /// A shortcut another app has: the one tried last, or the stored one when the dock started.
    var taken: String?
    /// The real Dock was hidden already when the switch went on (Question 9).
    var hiddenAlready = false
    /// How many apps the last copy of the macOS Dock's added.
    var copied: Int?
}

struct DockPage: View {
    @ObservedObject var model: SettingsModel
    var theme: Theme

    /// The size slider runs 0 to 1 over the sizes, in steps of 4 pt.
    private static let step = 4.0
    private static var low: Double { Double(Dock.sizes.lowerBound) }
    private static var span: Double { Double(Dock.sizes.upperBound - Dock.sizes.lowerBound) }

    var body: some View {
        let dock = model.state.dock
        SettingsPageBody(theme: theme) {
            SettingsGroup(
                note: "A dock of Meniscus’s own at the foot of every display. While it is on, the macOS Dock is hidden, and its "
                    + "settings are put back exactly when you turn this off or quit.", theme: theme
            ) {
                SettingsSwitch(label: "Dock", isOn: Binding(get: { dock.on }, set: model.setDock), theme: theme)
            }
            if dock.on, dock.hiddenAlready {
                SettingsGroup(theme: theme) {
                    SettingsAlert(text: "The macOS Dock was hidden already, by another dock app. Meniscus leaves it as it is, and puts nothing back.",
                                  symbol: "info.circle", theme: theme)
                }
            }
            SettingsGroup(title: "Size and Hiding", note: "That is a question from Claude Code, or a reminder that comes due. Its widget has to be at the dock.", theme: theme) {
                SettingsSlider(label: "Size", value: Binding(get: { (dock.size - Self.low) / Self.span }, set: { model.setDockSize(Self.size($0)) }),
                               text: { "\(Int(Self.size($0))) pt" }, theme: theme)
                SettingsChoice(label: "Shows", selection: Binding(get: { dock.hides }, set: model.setDockHides),
                               options: [(false, "Always shown"), (true, "Hidden until the edge")], theme: theme)
                SettingsLine(label: "Hide and show", theme: theme) {
                    SettingsButton(title: dock.recording ? "Press a shortcut…" : dock.hotkey.label, strong: dock.recording, theme: theme, action: model.recordHotkey)
                }
                if let taken = dock.taken { SettingsAlert(text: "Another app has \(taken). Choose another.", theme: theme) }
                SettingsSwitch(label: "Come up when something needs you", isOn: Binding(get: { dock.comesUp }, set: model.setDockComesUp), theme: theme)
            }
            .disabled(!dock.on)
            SettingsGroup(title: "Notices", note: "A small piece that shows for two seconds when one of these changes, on the display the pointer is on.", theme: theme) {
                SettingsSwitch(label: "Show notices", isOn: Binding(get: { dock.notices.on }, set: { on in change { $0.on = on } }), theme: theme)
                if dock.notices.on {
                    SettingsLine(label: "Where: \(dock.notices.place.title.lowercased())", theme: theme) {
                        NoticePlacePicker(selection: Binding(get: { dock.notices.place }, set: { place in change { $0.place = place } }), theme: theme)
                    }
                    ForEach(NoticeKind.allCases, id: \.self) { kind in
                        SettingsSwitch(label: kind.title, isOn: Binding(get: { !dock.notices.off.contains(kind) }, set: { on in
                            change { if on { $0.off.remove(kind) } else { $0.off.insert(kind) } }
                        }), theme: theme)
                    }
                }
            }
            .disabled(!dock.on)
            SettingsGroup(note: "Adds the apps that are missing, at the end. Nothing is removed or moved.", theme: theme) {
                SettingsLine(label: "The macOS Dock’s apps", theme: theme) {
                    SettingsButton(title: "Copy Again", theme: theme, action: model.copyDockApps)
                }
                if let copied = dock.copied {
                    SettingsRemark(text: copied == 0 ? "None were missing." : "\(copied) \(copied == 1 ? "app was" : "apps were") added.", theme: theme)
                }
            }
            .disabled(!dock.on)
        }
        // Another page: the next key is no longer the dock's.
        .onDisappear { if model.state.dock.recording { model.stopRecording() } }
    }

    private func change(_ what: (inout NoticeChoice) -> Void) {
        var next = model.state.dock.notices
        what(&next)
        model.setNotices(next)
    }

    /// The size for a place on the slider, to the step.
    private static func size(_ value: Double) -> Double {
        low + (min(max(value, 0), 1) * span / step).rounded() * step
    }
}

/// A small screen with the nine places a notice can be at. A press on the one that is chosen shows it again.
private struct NoticePlacePicker: View {
    static let size = CGSize(width: 150, height: 88)
    @Binding var selection: NoticePlace
    var theme: Theme

    var body: some View {
        let line = theme.kit == .standard ? Color.primary : Color(theme.text), chosen = theme.kit == .standard ? Color.accentColor : Color(theme.accent)
        let shape = RoundedRectangle(cornerRadius: theme.cut?.control == 0 ? 0 : 9, style: .continuous)
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            ForEach([-1, 0, 1], id: \.self) { row in
                GridRow {
                    ForEach(NoticePlace.allCases.filter { $0.row == row }, id: \.self) { place in
                        Button { selection = place } label: {
                            Capsule().fill(place == selection ? chosen : line.opacity(0.22))
                                .frame(width: place == selection ? 32 : 24, height: 8)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(place.title)
                    }
                }
            }
        }
        // The menu bar.
        .padding(.top, 7)
        .background {
            ZStack(alignment: .top) {
                line.opacity(0.06)
                line.opacity(0.14).frame(height: 7)
            }
            .clipShape(shape)
        }
        .overlay { shape.strokeBorder(line.opacity(0.25), lineWidth: 1) }
        .frame(width: Self.size.width, height: Self.size.height)
        .animation(Motion.spring, value: selection)
        .accessibilityRepresentation { Picker("Where notices show", selection: $selection) { ForEach(NoticePlace.allCases, id: \.self) { Text($0.title).tag($0) } } }
    }
}

extension UserDefaults {
    /// Settings › Dock › Notices, as stored: what isn't there is as it starts.
    var noticeChoice: NoticeChoice {
        get {
            NoticeChoice(on: object(forKey: "dockNotices") as? Bool ?? true, off: Set((stringArray(forKey: "dockNoticesOff") ?? []).compactMap(NoticeKind.init)),
                         place: string(forKey: "dockNoticePlace").flatMap(NoticePlace.init) ?? .bottom)
        }
        set {
            set(newValue.on, forKey: "dockNotices")
            set(newValue.off.map(\.rawValue).sorted(), forKey: "dockNoticesOff")
            set(newValue.place.rawValue, forKey: "dockNoticePlace")
        }
    }

    /// Whether something that waits brings a hidden dock up.
    var dockComesUp: Bool { object(forKey: "dockComesUp") as? Bool ?? true }
}
