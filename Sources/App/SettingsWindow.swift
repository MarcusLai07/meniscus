// The settings window: how the bar looks, the icons on it, the clock and its calendars, the widgets,
// and the app itself, a small page each. The process is `accessory` only while it is open (docs/ENGINE.md 3), so
// the window can be used like any other; it goes back to background-only when it closes.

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
    /// Instead of an icon, for macOS's own.
    var symbol: String?
    var picture: CGImage?
    var pictureWidth: CGFloat
    var hidden: Bool
    var onBar: Bool
    var movable: Bool

    static func == (lhs: SettingsItem, rhs: SettingsItem) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.detail == rhs.detail && lhs.hidden == rhs.hidden
            && lhs.onBar == rhs.onBar && lhs.movable == rhs.movable && (lhs.picture == nil) == (rhs.picture == nil)
    }
}

enum SettingsPage: String, CaseIterable {
    case look = "Look", icons = "Icons", clock = "Clock", widgets = "Widgets", general = "General"
}

struct DisplayChoice: Equatable, Identifiable {
    var id: String
    var name: String
}

struct SettingsState: Equatable {
    var items: [SettingsItem] = []
    var menus = AppMenus.first
    var gatherHidden = true
    var captureAllowed = false
    var music = MusicLook.off
    var workspaces = true
    var timeline = TimelineEdge.left
    /// The display the timeline is on, by UUID, and those that are connected.
    var timelineDisplay = ""
    var displays: [DisplayChoice] = []
    var visualizer = VisualizerLook.off
    var hindrance: Visualizer.Hindrance?
    var login: LoginItem?
    var look = Look()
}

final class SettingsModel: ObservableObject {
    @Published var state = SettingsState()
    @Published var page = SettingsPage.look
    var setHidden: (ItemID, Bool) -> Void = { _, _ in }
    /// The shown items in their new order, from left to right.
    var arrange: ([ItemID]) -> Void = { _ in }
    var setMenus: (AppMenus) -> Void = { _ in }
    var setGather: (Bool) -> Void = { _ in }
    var setMusic: (MusicLook) -> Void = { _ in }
    var setWorkspaces: (Bool) -> Void = { _ in }
    var setTimeline: (TimelineEdge) -> Void = { _ in }
    var setTimelineDisplay: (String) -> Void = { _ in }
    var setVisualizer: (VisualizerLook) -> Void = { _ in }
    var setLook: (Look) -> Void = { _ in }
    var setLogin: (Bool) -> Void = { _ in }
    var allowCapture: () -> Void = {}
}

struct SettingsView: View {
    static let size = CGSize(width: 460, height: 580)

    @ObservedObject var model: SettingsModel
    @ObservedObject var clock: ClockModel
    var updates: Updates

    var body: some View {
        VStack(spacing: 0) {
            Picker("Page", selection: $model.page) {
                ForEach(SettingsPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented).labelsHidden()
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 4)
            switch model.page {
            case .look: LookPage(model: model)
            case .icons: IconsPage(model: model)
            case .clock: ClockPage(clock: clock, theme: model.state.look.theme)
            case .widgets: widgets
            case .general: GeneralPage(model: model, updates: updates)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
    }

    private var widgets: some View {
        Form {
            Section {
                Picker("Show the player", selection: Binding(get: { model.state.music }, set: model.setMusic)) {
                    Text("Off").tag(MusicLook.off)
                    Text("Desktop card").tag(MusicLook.card)
                    Text("Menu bar pill").tag(MusicLook.pill)
                }
            } header: {
                Text("YouTube Music")
            } footer: {
                Text("The card sits on the desktop and unfolds to browse. The pill sits in the first free gap on the bar and "
                    + "opens below it; on a full bar it shrinks, then waits for room. Off stops the music and keeps you signed in.")
                    .footnote()
            }
            Section {
                Toggle("Show desktops on the bar", isOn: Binding(get: { model.state.workspaces }, set: model.setWorkspaces))
            } header: {
                Text("Workspaces")
            } footer: {
                Text("Each desktop is a tile with the icons of its apps; click one to go there. It uses the “Switch to Desktop” "
                    + "shortcuts in System Settings › Keyboard that are on, or else moves one desktop at a time.")
                    .footnote()
            }
            Section {
                Picker("Show today", selection: Binding(get: { model.state.timeline }, set: model.setTimeline)) {
                    Text("Off").tag(TimelineEdge.off)
                    Text("Left edge").tag(TimelineEdge.left)
                    Text("Right edge").tag(TimelineEdge.right)
                }
                if model.state.displays.count > 1, model.state.timeline != .off {
                    Picker("Display", selection: Binding(get: { model.state.timelineDisplay }, set: model.setTimelineDisplay)) {
                        ForEach(model.state.displays) { Text($0.name).tag($0.id) }
                    }
                }
            } header: {
                Text("Timeline")
            } footer: {
                Text("Today’s hours down an edge of the desktop, with your events and a line for now. Point at an event to see "
                    + "what it is and join its call. It shows the calendars you choose under Clock.")
                    .footnote()
            }
            Section {
                Picker("Light on the desktop", selection: Binding(get: { model.state.visualizer }, set: model.setVisualizer)) {
                    Text("Off").tag(VisualizerLook.off)
                    Text("Aurora").tag(VisualizerLook.aurora)
                    Text("Curtain").tag(VisualizerLook.curtain)
                }
                if let hindrance = model.state.hindrance {
                    Label(hindrance.text, systemImage: "exclamationmark.triangle").font(.callout)
                    if hindrance == .silence {
                        Button("Privacy Settings…") {
                            if let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(pane) }
                        }
                    }
                }
            } header: {
                Text("Visualizer")
            } footer: {
                Text("Moves to whatever your Mac plays, behind your windows. Aurora fills the desktop; Curtain hangs from the menu bar. "
                    + "macOS asks once for System Audio Recording, and shows no dot for it. It listens only while something plays "
                    + "and the light is in view, and keeps nothing.")
                    .footnote()
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: Look

private struct LookPage: View {
    @ObservedObject var model: SettingsModel
    /// System Settings › Accessibility › Reduce transparency.
    @Environment(\.accessibilityReduceTransparency) private var solid

    var body: some View {
        let look = model.state.look
        Form {
            Section {
                BarPreview(theme: look.theme, menus: model.state.menus)
                swatches(look)
                if look.palette == "custom" {
                    picker("Background", \.base)
                    picker("Accent", \.accent)
                }
            } header: {
                Text("Colours")
            } footer: {
                Text("The same colours run through the bar, its panels and the widgets. macOS draws the app icons white or black "
                    + "to suit your wallpaper, so choose a background they read on.")
                    .footnote()
            }
            Section {
                Picker("Style", selection: Binding(get: { look.theme.style }, set: { style in change { $0.style = style } })) {
                    ForEach(BarStyle.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden()
                LabeledContent("Opacity") {
                    HStack {
                        Slider(value: Binding(get: { solid ? 1 : look.opacity }, set: { opacity in change { $0.opacity = opacity } }), in: 0 ... 1)
                            .labelsHidden().frame(width: 190).accessibilityLabel("Opacity")
                        Text((solid ? 1 : look.opacity).formatted(.percent.precision(.fractionLength(0))))
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 42, alignment: .trailing)
                    }
                }
                .disabled(solid)
                Picker("App menus", selection: Binding(get: { model.state.menus }, set: model.setMenus)) {
                    ForEach(AppMenus.allCases, id: \.self) { Text($0.name).tag($0) }
                }
            } header: {
                Text("Style")
            } footer: {
                Text(solid ? "Everything stays solid while Reduce transparency is on in System Settings."
                    : "Opacity is for the bar and the Timeline. The panels that open from the bar stay solid.")
                    .footnote()
            }
        }
        .formStyle(.grouped)
    }

    private func swatches(_ look: Look) -> some View {
        let custom = Look(palette: "custom", base: look.base, accent: look.accent).colours
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 8), spacing: 8) {
                ForEach(Palette.all + [custom]) { palette in
                    Button { change { $0.palette = palette.id } } label: { Swatch(palette: palette, chosen: palette.id == look.palette) }
                        .buttonStyle(.plain)
                        .help(palette.name)
                        .accessibilityLabel(palette.name)
                        .accessibilityAddTraits(palette.id == look.palette ? .isSelected : [])
                }
            }
            Text(look.colours.name).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
    }

    private func picker(_ title: String, _ part: WritableKeyPath<Look, RGBA>) -> some View {
        ColorPicker(title, selection: Binding(get: { Color(model.state.look[keyPath: part]) }, set: { color in
            guard let color = NSColor(color).usingColorSpace(.sRGB) else { return }
            let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { UInt32((max(0, min(1, $0)) * 255).rounded()) }
            change { $0[keyPath: part] = RGBA(parts[0] << 16 | parts[1] << 8 | parts[2]) }
        }), supportsOpacity: false)
    }

    private func change(_ edit: (inout Look) -> Void) {
        var look = model.state.look
        edit(&look)
        model.setLook(look)
    }
}

private struct Swatch: View {
    var palette: Palette
    var chosen: Bool

    var body: some View {
        ZStack {
            Circle().fill(Color(palette.base))
            Circle().inset(by: 8).fill(LinearGradient(colors: palette.glow.map { Color($0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
            if palette.id == "custom" { Image(systemName: "eyedropper").font(.system(size: 9, weight: .bold)).foregroundStyle(Color(palette.accent.ink)) }
            if chosen { Circle().inset(by: -3).strokeBorder(Color.accentColor, lineWidth: 2) }
        }
        .frame(width: 32, height: 32)
        .padding(3)
        .contentShape(Circle())
    }
}

// MARK: Icons

private struct IconsPage: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        let state = model.state, shown = state.items.filter { !$0.hidden }, hidden = state.items.filter(\.hidden)
        VStack(spacing: 0) {
            List {
                Section("On the bar, from left to right") {
                    ForEach(shown) { row($0).moveDisabled(!$0.movable) }
                        .onMove { from, to in
                            var ids = shown.map(\.id)
                            ids.move(fromOffsets: from, toOffset: to)
                            model.arrange(ids)
                        }
                    if shown.isEmpty { Text("No icons read yet.").foregroundStyle(.secondary) }
                }
                if !hidden.isEmpty { Section("Hidden") { ForEach(hidden) { row($0) } } }
            }
            .listStyle(.inset)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 20).padding(.top, 8)
            VStack(alignment: .leading, spacing: 8) {
                Text("Drag to arrange. The icons move when this window closes; the pointer moves by itself for a moment while they do. "
                    + "The order is kept, also when apps start again, and follows any icon you hold ⌘ and drag on the bar.")
                    .footnote()
                Toggle("Gather hidden icons at the left", isOn: Binding(get: { state.gatherHidden }, set: model.setGather))
                if !state.captureAllowed {
                    HStack {
                        Text("Hidden icons show as app icons without Screen Recording.")
                        Spacer()
                        Button("Allow…", action: model.allowCapture)
                    }
                }
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
    }

    private func row(_ item: SettingsItem) -> some View {
        HStack(spacing: 10) {
            // One width for all, so that the names line up.
            picture(item).frame(width: 46, height: 22)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).lineLimit(1)
                let detail = item.onBar ? item.detail : "Not on the bar now"
                if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 8)
            Button { model.setHidden(item.id, !item.hidden) } label: {
                Image(systemName: item.hidden ? "eye.slash" : "eye").frame(width: 26, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(item.hidden ? .secondary : .primary)
            .help(item.hidden ? "Show on the bar" : "Hide")
            .accessibilityLabel(item.hidden ? "Show \(item.name)" : "Hide \(item.name)")
            if !item.hidden {
                if item.movable {
                    Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).frame(width: 16).accessibilityHidden(true)
                } else {
                    let reason = "Its app has several icons and no names for them, so this one stays where it is."
                    Image(systemName: "pin").foregroundStyle(.tertiary).frame(width: 16).help(reason).accessibilityLabel(reason)
                }
            }
        }
        .frame(height: 32)
    }

    @ViewBuilder private func picture(_ item: SettingsItem) -> some View {
        if let picture = item.picture {
            let scale = CGFloat(picture.width) / max(item.pictureWidth, 1)
            // A wide one is made to fit.
            Image(decorative: picture, scale: max(scale, CGFloat(picture.width) / 46))
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.75)))
        } else if let icon = item.icon {
            Image(nsImage: icon).resizable().frame(width: 20, height: 20)
        } else {
            Image(systemName: item.symbol ?? "menubar.rectangle").font(.system(size: 14)).foregroundStyle(.secondary)
        }
    }
}

// MARK: Clock

private struct ClockPage: View {
    @ObservedObject var clock: ClockModel
    var theme: Theme

    var body: some View {
        Form {
            Section("Clock") {
                HStack(spacing: 0) {
                    ForEach(ClockFace.allCases) { face in
                        Button { clock.face = face } label: { choice(face) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(face.name)
                            .accessibilityAddTraits(face == clock.face ? .isSelected : [])
                    }
                }
            }
            Section {
                Toggle("Count down to the next event", isOn: $clock.countsDown)
            } footer: {
                Text("From ten minutes before, the clock shows the minutes left in place of the date, with a button to join a video call.")
                    .footnote()
            }
            if let note = clock.access.note {
                Section("Calendars") {
                    Label(note.text, systemImage: note.symbol).foregroundStyle(.secondary)
                    if clock.access == .unasked { Button("Show My Events…") { clock.ask() } }
                    if clock.access == .refused { Button("Calendar Settings…") { clock.openPrivacySettings() } }
                }
            }
            ForEach(accounts, id: \.name) { account in
                Section {
                    ForEach(account.calendars) { calendar in
                        Toggle(isOn: binding([calendar])) {
                            HStack(spacing: 8) {
                                Circle().fill(Color(calendar.color)).frame(width: 9, height: 9)
                                Text(calendar.name).lineLimit(1)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text(account.name)
                        Spacer()
                        Toggle("All of \(account.name)", isOn: binding(account.calendars)).labelsHidden().controlSize(.mini)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .controlSize(.small)
    }

    private func choice(_ face: ClockFace) -> some View {
        let chosen = face == clock.face
        return VStack(spacing: 5) {
            AnalogClock(theme: theme, face: face, date: Self.sample).frame(width: 50, height: 50)
            Text(face.name).font(.caption).foregroundStyle(chosen ? Color(theme.text) : Color(theme.secondaryText))
        }
        .frame(maxWidth: .infinity).padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(theme.panelFill)).padding(.horizontal, 2))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.accentColor, lineWidth: chosen ? 2 : 0).padding(.horizontal, 2))
        .contentShape(Rectangle())
    }

    /// Nine minutes past ten, as in a shop window.
    private static let sample = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 10, minute: 9, second: 36)) ?? Date()

    private var accounts: [(name: String, calendars: [CalendarChoice])] {
        Dictionary(grouping: clock.calendars, by: \.account).sorted { $0.key < $1.key }.map { (name: $0.key, calendars: $0.value) }
    }

    /// On while any of them is.
    private func binding(_ calendars: [CalendarChoice]) -> Binding<Bool> {
        let ids = calendars.map(\.id)
        return Binding(get: { !ids.allSatisfy(clock.off.contains) }, set: { clock.set(ids, on: $0) })
    }
}

// MARK: General

private struct GeneralPage: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var updates: Updates

    var body: some View {
        Form {
            if let login = model.state.login {
                Section("When You Log In") {
                    Toggle("Open Meniscus", isOn: Binding(get: { login != .off }, set: model.setLogin))
                    if login == .refused {
                        LabeledContent("It is turned off in System Settings.") { Button("Login Items…", action: LoginItem.openSettings) }
                    }
                }
            }
            if let version = updates.version {
                Section {
                    LabeledContent("This is Meniscus \(version)") {
                        if updates.state.isBusy { ProgressView().controlSize(.small) }
                        Button("Check Now") { updates.look(byHand: true) }.disabled(updates.state.isBusy)
                    }
                    found
                } header: {
                    Text("Updates")
                } footer: {
                    Text("It looks once a day on its own page on GitHub, with the GitHub CLI’s sign-in, which it doesn’t keep. "
                        + "An update restarts Meniscus, so music in its player stops. The version before goes to the Trash.")
                        .footnote()
                }
            } else {
                Section("Updates") { Text("Only the packed app can update itself.").foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder private var found: some View {
        switch updates.state {
        case .unknown, .checking: EmptyView()
        case let .latest(time): Text("Nothing newer was out on \(time.formatted(.dateTime.day().month().hour().minute())).").foregroundStyle(.secondary)
        case let .offered(release): offer(release)
        case let .installing(release): Text("Getting Meniscus \(release.version)…").foregroundStyle(.secondary)
        case let .failed(reason, release):
            Label(reason, systemImage: "exclamationmark.triangle").fixedSize(horizontal: false, vertical: true)
            if let release { offer(release) }
        }
    }

    @ViewBuilder private func offer(_ release: Release) -> some View {
        LabeledContent("Meniscus \(release.version) is out") {
            Button("Update and Restart", action: updates.install).buttonStyle(.borderedProminent)
        }
        if !release.notes.isEmpty { Text(Self.plain(release.notes)).font(.callout).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
    }

    /// Notes are Markdown: bold and links are drawn, and a list keeps its lines.
    private static func plain(_ notes: String) -> AttributedString {
        let lines = notes.replacing("\r\n", with: "\n").replacing(#/(?m)^[-*] /#, with: "• ").replacing(#/(?m)^\#+ /#, with: "")
        return (try? AttributedString(markdown: lines, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(lines)
    }
}

private extension View {
    /// The notes under a section, which a form would set to the right.
    func footnote() -> some View {
        font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private let clock: ClockModel
    private var window: NSWindow?
    /// The app to give focus back to: going background-only again would leave it to chance.
    private var previous: NSRunningApplication?
    var onClose: () -> Void = {}

    var isOpen: Bool { window != nil }

    init(clock: ClockModel) { self.clock = clock }

    @MainActor func show() {
        if window == nil {
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: SettingsView.size),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = "Meniscus"
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(model: model, clock: clock, updates: .shared))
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
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.close() }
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
