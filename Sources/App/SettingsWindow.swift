// Stage 2b (docs/ENGINE.md §6): a small settings window for which items are hidden, saved as
// wishes by `ItemID`. The process is `accessory` only while it is open (3), so the window can
// be used like any other; it goes back to background-only when it closes.

import AppKit
import BarModel
import Engine
import SwiftUI

/// One row: an item on the bar now, or one hidden earlier that isn't there now, so a hidden
/// item is never lost.
struct SettingsItem: Identifiable, Equatable {
    var id: ItemID
    var name: String
    var detail: String
    var icon: NSImage?
    var picture: CGImage?
    var pictureWidth: CGFloat
    var hidden: Bool
    var onBar: Bool

    static func == (lhs: SettingsItem, rhs: SettingsItem) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.detail == rhs.detail && lhs.hidden == rhs.hidden
            && lhs.onBar == rhs.onBar && (lhs.picture == nil) == (rhs.picture == nil)
    }
}

struct SettingsState: Equatable {
    var items: [SettingsItem] = []
    var collapseMenus = true
    var gatherHidden = true
    var captureAllowed = false
    var music = MusicLook.off
    var workspaces = true
}

final class SettingsModel: ObservableObject {
    @Published var state = SettingsState()
    var setHidden: (ItemID, Bool) -> Void = { _, _ in }
    var setCollapse: (Bool) -> Void = { _ in }
    var setGather: (Bool) -> Void = { _ in }
    var setMusic: (MusicLook) -> Void = { _ in }
    var setWorkspaces: (Bool) -> Void = { _ in }
    var allowCapture: () -> Void = {}
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        let state = model.state
        Form {
            Section {
                Picker("Show the player", selection: Binding(get: { state.music }, set: model.setMusic)) {
                    Text("Off").tag(MusicLook.off)
                    Text("Desktop card").tag(MusicLook.card)
                    Text("Menu bar pill").tag(MusicLook.pill)
                }
            } header: {
                Text("YouTube Music")
            } footer: {
                Text("The card sits on the desktop and unfolds to browse. The pill sits in the first free gap on the bar and "
                    + "opens below it; on a full bar it shrinks, then waits for room. Off stops the music and keeps you signed in.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Show desktops on the bar", isOn: Binding(get: { state.workspaces }, set: model.setWorkspaces))
            } header: {
                Text("Workspaces")
            } footer: {
                Text("Each desktop is a tile with the icons of its apps; click one to go there. It uses the “Switch to Desktop” "
                    + "shortcuts in System Settings › Keyboard that are on, or else moves one desktop at a time.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                ForEach(state.items) { item in
                    Toggle(isOn: Binding(get: { item.hidden }, set: { model.setHidden(item.id, $0) })) {
                        HStack(spacing: 10) {
                            picture(item).frame(width: max(item.pictureWidth, 22), height: 22)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(item.name)
                                Text(item.onBar ? item.detail : "Not on the bar now")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if state.items.isEmpty {
                    Text("No items read yet.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Hidden items")
            } footer: {
                Text("A hidden item is covered on the bar and listed in the bar that opens below it. "
                    + "Battery, Control Center and Clock are always under the status pill.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("Gather hidden items at the left", isOn: Binding(get: { state.gatherHidden }, set: model.setGather))
            } header: {
                Text("Order")
            } footer: {
                Text("Hidden items move to the left end of the bar when this window closes; the pointer moves by itself "
                    + "for a moment while they do. An item you show again goes back where it was. "
                    + "To put shown items in another order, hold ⌘ and drag them on the bar.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Pictures") {
                if state.captureAllowed {
                    Label("The reveal bar shows pictures of hidden items.", systemImage: "checkmark.circle")
                } else {
                    HStack {
                        Text("Without Screen Recording, the reveal bar shows app icons.")
                        Spacer()
                        Button("Allow…", action: model.allowCapture)
                    }
                }
            }
            Section("App menus") {
                Toggle("Collapse app menus behind “⋯”", isOn: Binding(get: { state.collapseMenus }, set: model.setCollapse))
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 560)
    }

    @ViewBuilder private func picture(_ item: SettingsItem) -> some View {
        if let picture = item.picture {
            Image(decorative: picture, scale: CGFloat(picture.width) / max(item.pictureWidth, 1))
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75)))
        } else if let icon = item.icon {
            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: "menubar.rectangle")
        }
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private var window: NSWindow?
    /// The app to give focus back to: going background-only again would leave it to chance.
    private var previous: NSRunningApplication?
    var onClose: () -> Void = {}

    var isOpen: Bool { window != nil }

    func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 560),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "menubar-fluid"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model))
            window.delegate = self
            window.center()
            self.window = window
        }
        let front = NSWorkspace.shared.frontmostApplication
        if front != .current { previous = front }
        // A background-only process can't own a usable window (3).
        NSApp.setActivationPolicy(.accessory)
        // The plain `activate()` waits for the front app to give way, which it never does: the
        // window opened behind it (seen live 2026-12-16).
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        window = nil
        if let previous, !previous.isTerminated {
            NSApp.yieldActivation(to: previous)
            previous.activate(from: .current)
        }
        previous = nil
        NSApp.setActivationPolicy(.prohibited)
        onClose()
    }
}
