// Settings › Dock (docs/DOCK.md, "Settings › Dock"): the switch, the size, which way it hides, the hotkey, and copying the
// macOS Dock's apps again.

import AppKit
import BarModel
import SwiftUI

struct SettingsDock: Equatable {
    var on = false
    /// The icons' size, in points.
    var size: Double = Double(Dock.startSize)
    var hides = false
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
            SettingsGroup(title: "Size and Hiding", theme: theme) {
                SettingsSlider(label: "Size", value: Binding(get: { (dock.size - Self.low) / Self.span }, set: { model.setDockSize(Self.size($0)) }),
                               text: { "\(Int(Self.size($0))) pt" }, theme: theme)
                SettingsChoice(label: "Shows", selection: Binding(get: { dock.hides }, set: model.setDockHides),
                               options: [(false, "Always shown"), (true, "Hidden until the edge")], theme: theme)
                SettingsLine(label: "Hide and show", theme: theme) {
                    SettingsButton(title: dock.recording ? "Press a shortcut…" : dock.hotkey.label, strong: dock.recording, theme: theme, action: model.recordHotkey)
                }
                if let taken = dock.taken { SettingsAlert(text: "Another app has \(taken). Choose another.", theme: theme) }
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

    /// The size for a place on the slider, to the step.
    private static func size(_ value: Double) -> Double {
        low + (min(max(value, 0), 1) * span / step).rounded() * step
    }
}
