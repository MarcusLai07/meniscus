// The settings window: how the bar looks, the icons on it, the clock and its calendars, the widgets,
// and the app itself, a small page each. The process is `accessory` only while it is open (docs/ENGINE.md 3), so
// the window can be used like any other; it goes back to background-only when it closes.

import AppKit
import BarModel
import Combine
import Engine
import SwiftUI

/// One row: an item on the bar now, one macOS has no room for, or one hidden earlier that isn't
/// there now, so no item is lost.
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
    /// On the bar, but in macOS's overflow for want of room, which lists nothing while it is closed (`Order.crowdedOut`).
    var noRoom = false

    static func == (lhs: SettingsItem, rhs: SettingsItem) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.detail == rhs.detail && lhs.hidden == rhs.hidden
            && lhs.onBar == rhs.onBar && lhs.movable == rhs.movable && lhs.noRoom == rhs.noRoom && (lhs.picture == nil) == (rhs.picture == nil)
    }
}

enum SettingsPage: String, CaseIterable {
    case look = "Look", icons = "Icons", clock = "Clock", widgets = "Widgets", dock = "Dock", general = "General"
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
    var workspaces = WorkspacesPlace.bar
    var timeline = TimelineEdge.left
    /// Which side of the dock Music and the desktops are, when they are there.
    var musicSide = ShelfSide.right
    var workspacesSide = ShelfSide.left
    /// Whether the dock is on, for what is chosen to be at it.
    var dockOn = false
    /// The display the timeline is on, by UUID, and those that are connected.
    var timelineDisplay = ""
    var displays: [DisplayChoice] = []
    var visualizer = VisualizerLook.off
    var hindrance: Visualizer.Hindrance?
    var login: LoginItem?
    var look = Look()
    var dock = SettingsDock()
}

final class SettingsModel: ObservableObject {
    @Published var state = SettingsState()
    /// What the window itself was laid out with when it was opened. It keeps that until it closes, or what is under the pointer
    /// would move away as other styles are tried. Its colours follow at once, as do the small bar and the real one.
    var opened = Look()
    /// As if Reduce transparency were on, for a picture.
    var isSolid = false
    @Published var page = SettingsPage.look { didSet { if page != oldValue, page != .widgets { widget = nil } } }
    /// The tray's (docs/WIDGETS.md), and whose own page is open.
    var widgets: WidgetCenter?
    @Published var widget: WidgetEntry?
    /// Whose page was left for the list, which then shows its line again.
    var left: WidgetEntry?
    func leaveWidget() { (left, widget) = (widget, nil) }
    var setHidden: (ItemID, Bool) -> Void = { _, _ in }
    /// The shown items in their new order, from left to right.
    var arrange: ([ItemID]) -> Void = { _ in }
    var setMenus: (AppMenus) -> Void = { _ in }
    var setGather: (Bool) -> Void = { _ in }
    var setMusic: (MusicLook) -> Void = { _ in }
    var setWorkspaces: (WorkspacesPlace) -> Void = { _ in }
    var setMusicSide: (ShelfSide) -> Void = { _ in }
    var setWorkspacesSide: (ShelfSide) -> Void = { _ in }
    var setTimeline: (TimelineEdge) -> Void = { _ in }
    var setTimelineDisplay: (String) -> Void = { _ in }
    var setVisualizer: (VisualizerLook) -> Void = { _ in }
    var setLook: (Look) -> Void = { _ in }
    var setLogin: (Bool) -> Void = { _ in }
    var setDock: (Bool) -> Void = { _ in }
    /// In points.
    var setDockSize: (Double) -> Void = { _ in }
    var setDockHides: (Bool) -> Void = { _ in }
    var setDockComesUp: (Bool) -> Void = { _ in }
    var setNotices: (NoticeChoice) -> Void = { _ in }
    /// Takes the next key pressed with two of ⌃ ⌥ ⌘ as the dock's hotkey.
    var recordHotkey: () -> Void = {}
    var stopRecording: () -> Void = {}
    var copyDockApps: () -> Void = {}
    var allowCapture: () -> Void = {}

    /// What the window is drawn with. It is always solid.
    var theme: Theme {
        var look = state.look
        look.opacity = 1
        guard opened.theme.kit != look.theme.kit || opened.text != look.text else { return look.theme }
        (look.style, look.text) = (opened.theme.style, opened.text)
        return look.theme
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel
    @ObservedObject var clock: ClockModel
    var updates: Updates
    /// Other than the window's own, for a picture.
    var height: CGFloat?

    var body: some View {
        let theme = model.theme, sizes = theme.kit.settings
        SettingsBack(theme: theme) {
            VStack(spacing: 0) {
                SettingsChoice(label: "Page", selection: $model.page, options: SettingsPage.allCases.map { ($0, $0.rawValue) }, kind: .tabs, theme: theme)
                    .padding(sizes.tabs)
                switch model.page {
                case .look: LookPage(model: model, theme: theme)
                case .icons: IconsPage(model: model, theme: theme)
                case .clock: ClockPage(clock: clock, theme: theme)
                case .widgets:
                    switch model.widget {
                    case nil: WidgetsPage(model: model, theme: theme)
                    case let .tray(kind): if let center = model.widgets { WidgetPage(center: center, widget: center.widget(kind), theme: theme, back: model.leaveWidget) }
                    case let entry?: LargeWidgetPage(model: model, entry: entry, theme: theme)
                    }
                case .dock: DockPage(model: model, theme: theme)
                case .general: GeneralPage(model: model, updates: updates, theme: theme)
                }
            }
            .frame(width: sizes.window.width, height: height ?? sizes.window.height)
        }
    }
}

// MARK: Widgets

private struct WidgetsPage: View {
    @ObservedObject var model: SettingsModel
    var theme: Theme

    var body: some View {
        ScrollViewReader { list in
            groups.onAppear {
                guard let left = model.left else { return }
                model.left = nil
                // macOS's form doesn't follow this, now or a moment later, and starts at its top (tried 2026-12-23).
                list.scrollTo(left, anchor: .center)
            }
        }
    }

    private var groups: some View {
        SettingsPageBody(theme: theme) {
            ForEach(WidgetEntry.groups) { group in
                let entries = group.entries.filter { if case .tray = $0 { model.widgets != nil } else { true } }
                if !entries.isEmpty {
                    SettingsGroup(title: group.title, note: group.id == WidgetEntry.groups.first?.id ? "Click a name for more. One that is off reads nothing." : nil, theme: theme) {
                        ForEach(entries) { line($0).id($0) }
                    }
                }
            }
            if let center = model.widgets { TraySide(center: center, theme: theme) }
        }
    }

    @ViewBuilder private func line(_ entry: WidgetEntry) -> some View {
        let state = model.state, open = { model.widget = entry }
        switch entry {
        case .music:
            WidgetLine(entry: entry, selection: Binding(get: { model.state.music }, set: model.setMusic), options: LargeWidgetPage.music, isOn: state.music != .off,
                       trouble: state.music == .dock && !state.dockOn ? TrayLine.waits : nil, theme: theme, open: open)
        case .workspaces:
            WidgetLine(entry: entry, selection: Binding(get: { model.state.workspaces }, set: model.setWorkspaces), options: LargeWidgetPage.workspaces, isOn: state.workspaces != .off,
                       trouble: state.workspaces == .dock && !state.dockOn ? TrayLine.waits : nil, theme: theme, open: open)
        case .timeline:
            WidgetLine(entry: entry, selection: Binding(get: { model.state.timeline }, set: model.setTimeline), options: LargeWidgetPage.timeline, isOn: state.timeline != .off,
                       trouble: state.timeline == .dock && !state.dockOn ? "Dock is off: at the left" : nil, theme: theme, open: open)
        case .visualizer:
            WidgetLine(entry: entry, selection: Binding(get: { model.state.visualizer }, set: model.setVisualizer), options: LargeWidgetPage.visualizer, isOn: state.visualizer != .off,
                       trouble: state.hindrance == nil ? nil : "Stands still: see why", theme: theme, open: open)
        case let .tray(kind):
            if let center = model.widgets { TrayLine(center: center, kind: kind, theme: theme, open: open) }
        }
    }
}

/// The page of one of the four that aren't in the tray.
private struct LargeWidgetPage: View {
    static let music: [(MusicLook, String)] = [(.off, "Off"), (.card, "Desktop"), (.pill, "Menu bar"), (.dock, "Dock")]
    static let workspaces: [(WorkspacesPlace, String)] = [(.off, "Off"), (.bar, "Menu bar"), (.dock, "Dock")]
    static let timeline: [(TimelineEdge, String)] = [(.off, "Off"), (.left, "Left edge"), (.right, "Right edge"), (.dock, "Under dock")]
    static let visualizer: [(VisualizerLook, String)] = [(.off, "Off"), (.aurora, "Aurora"), (.curtain, "Curtain"), (.tide, "Tide")]

    @ObservedObject var model: SettingsModel
    var entry: WidgetEntry
    var theme: Theme

    var body: some View {
        let state = model.state
        SettingsPageBody(theme: theme) {
            WidgetPageTitle(entry: entry, theme: theme, back: model.leaveWidget)
            switch entry {
            case .music:
            SettingsWidget(
                title: "Where",
                note: "The card sits on the desktop and unfolds to browse. The pill sits in the first free gap on the bar and "
                    + "opens below it; on a full bar it shrinks, then waits for room. At the dock it has a capsule beside it and opens "
                    + "above. Off stops the music and keeps you signed in.",
                picture: .music(state.music), theme: theme
            ) {
                SettingsChoice(label: "Show the player", selection: Binding(get: { model.state.music }, set: model.setMusic),
                               options: Self.music, kind: .card, theme: theme)
                if state.music == .dock { dockSide(Binding(get: { model.state.musicSide }, set: model.setMusicSide), instead: "on the bar") }
            }
            case .workspaces:
            SettingsWidget(
                title: "Where",
                note: "Each desktop is a tile with the icons of its apps; click one to go there. It uses the “Switch to Desktop” "
                    + "shortcuts in System Settings › Keyboard that are on, or else moves one desktop at a time. At the dock, each "
                    + "display's dock has its own desktops.",
                picture: .workspaces(state.workspaces), theme: theme
            ) {
                SettingsChoice(label: "Show desktops", selection: Binding(get: { model.state.workspaces }, set: model.setWorkspaces),
                               options: Self.workspaces, kind: .card, theme: theme)
                if state.workspaces == .dock { dockSide(Binding(get: { model.state.workspacesSide }, set: model.setWorkspacesSide), instead: "on the bar") }
            }
            case .timeline:
            SettingsWidget(
                title: "Where",
                note: "Today’s hours down an edge of the desktop, or along under the dock, with your events and a line for now. Point "
                    + "at an event to see what it is and join its call. It shows the calendars you choose under Clock.",
                picture: .timeline(state.timeline), theme: theme
            ) {
                SettingsChoice(label: "Show today", selection: Binding(get: { model.state.timeline }, set: model.setTimeline),
                               options: Self.timeline, kind: .card, theme: theme)
                if state.timeline == .dock, !state.dockOn { SettingsNote(text: "Until the dock is on, it is at the left edge.", theme: theme) }
                if state.displays.count > 1, state.timeline != .off {
                    SettingsChoice(label: "Display", selection: Binding(get: { model.state.timelineDisplay }, set: model.setTimelineDisplay),
                                   options: state.displays.map { ($0.id, $0.name) }, theme: theme)
                }
            }
            case .visualizer:
            SettingsWidget(
                title: "Light",
                note: "Moves to whatever your Mac plays, behind your windows. Aurora fills the desktop, Curtain hangs from the menu bar, and Tide is a sea at the bottom. "
                    + "macOS asks once for System Audio Recording, and shows no dot for it. It listens only while something plays "
                    + "and the light is in view, and keeps nothing.",
                picture: .visualizer(state.visualizer), theme: theme
            ) {
                SettingsChoice(label: "Light on the desktop", selection: Binding(get: { model.state.visualizer }, set: model.setVisualizer),
                               options: Self.visualizer, kind: .card, theme: theme)
                if let hindrance = state.hindrance {
                    SettingsAlert(text: hindrance.text, theme: theme).font(.callout)
                    if hindrance == .silence {
                        SettingsButton(title: "Privacy Settings…", theme: theme) {
                            if let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") { NSWorkspace.shared.open(pane) }
                        }
                    }
                }
            }
            case .tray: EmptyView()
            }
        }
    }

    /// Which side of the dock, and where it is until the dock is on.
    @ViewBuilder private func dockSide(_ side: Binding<ShelfSide>, instead: String) -> some View {
        SettingsChoice(label: "Side of the dock", selection: side, options: [(.left, "Left"), (.right, "Right")], kind: .few, theme: theme)
        if !model.state.dockOn { SettingsNote(text: "Until the dock is on, it is \(instead).", theme: theme) }
    }
}

// MARK: Look

private struct LookPage: View {
    @ObservedObject var model: SettingsModel
    /// System Settings › Accessibility › Reduce transparency.
    @Environment(\.accessibilityReduceTransparency) private var reduced
    var theme: Theme

    var body: some View {
        let look = model.state.look, above = theme.kit.settings.previewAbove, solid = reduced || model.isSolid
        SettingsPageBody(theme: theme) {
            if above { BarPreview(theme: look.theme, menus: model.state.menus, under: 46) }
            SettingsGroup(
                title: "Colours",
                note: "The same colours run through the bar, its panels and the widgets. macOS draws the app icons white or black "
                    + "to suit your wallpaper, so choose a background they read on.", theme: theme
            ) {
                if !above { BarPreview(theme: look.theme, menus: model.state.menus) }
                swatches(look)
                if look.palette == "custom" {
                    SettingsColour(label: "Background", colour: colour(\.base), theme: theme)
                    SettingsColour(label: "Accent", colour: colour(\.accent), theme: theme)
                }
                SettingsSwitch(label: "Battery and load in green, yellow and red", isOn: Binding(get: { look.levels }, set: { on in change { $0.levels = on } }), theme: theme)
            } trailing: {
                if above { name(look) }
            }
            SettingsGroup(
                title: "Style",
                note: solid ? "Everything stays solid while Reduce transparency is on in System Settings."
                    : "Opacity is for the bar and the Timeline. The panels that open from the bar stay solid.", theme: theme
            ) {
                SettingsStyles(style: Binding(get: { look.theme.style }, set: { style in change { $0.style = style } }), palette: look.colours, theme: theme)
                SettingsSlider(label: "Opacity", value: Binding(get: { solid ? 1 : look.opacity }, set: { opacity in change { $0.opacity = opacity } }), theme: theme)
                    .disabled(solid)
                SettingsChoice(label: "Text size", selection: Binding(get: { look.text.size }, set: { size in change { $0.text.size = size } }),
                               options: TextLook.Size.allCases.map { ($0, $0.name) }, kind: .few, theme: theme)
                // Only Liquid draws its words heavier than macOS does. Its own window keeps the line, or the styles would move as they are tried.
                if look.theme.kit != .standard || theme.kit != .standard {
                    SettingsSwitch(label: "Bold text", isOn: Binding(get: { look.text.isBold }, set: { bold in change { $0.text.isBold = bold } }), theme: theme)
                        .disabled(look.theme.kit != .liquid)
                }
                SettingsChoice(label: "App menus", selection: Binding(get: { model.state.menus }, set: model.setMenus),
                               options: AppMenus.allCases.map { ($0, $0.name) }, theme: theme)
            }
        }
    }

    private func swatches(_ look: Look) -> some View {
        let custom = Look(palette: "custom", base: look.base, accent: look.accent).colours
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 8), spacing: 8) {
                ForEach(Palette.all + [custom]) { palette in
                    Button { change { $0.palette = palette.id } } label: { SettingsSwatch(palette: palette, chosen: palette.id == look.palette, theme: theme) }
                        .buttonStyle(.plain)
                        .help(palette.name)
                        .accessibilityLabel(palette.name)
                        .accessibilityAddTraits(palette.id == look.palette ? .isSelected : [])
                }
            }
            if !theme.kit.settings.previewAbove { name(look).frame(maxWidth: .infinity) }
        }
    }

    private func name(_ look: Look) -> some View { SettingsNote(text: look.colours.name, theme: theme).fixedSize() }

    private func colour(_ part: WritableKeyPath<Look, RGBA>) -> Binding<Color> {
        Binding(get: { Color(model.state.look[keyPath: part]) }, set: { color in
            guard let color = NSColor(color).usingColorSpace(.sRGB) else { return }
            let parts = [color.redComponent, color.greenComponent, color.blueComponent].map { UInt32((max(0, min(1, $0)) * 255).rounded()) }
            change { $0[keyPath: part] = RGBA(parts[0] << 16 | parts[1] << 8 | parts[2]) }
        })
    }

    private func change(_ edit: (inout Look) -> Void) {
        var look = model.state.look
        edit(&look)
        model.setLook(look)
    }
}

// MARK: Icons

private struct IconsPage: View {
    @ObservedObject var model: SettingsModel
    var theme: Theme

    var body: some View {
        let state = model.state, shown = state.items.filter { !$0.hidden }, hidden = state.items.filter(\.hidden)
        VStack(spacing: 0) {
            SettingsIconList(theme: theme) {
                SettingsIconKind(title: "On the bar, from left to right", theme: theme) {
                    ForEach(shown) { row($0, in: shown).moveDisabled(!$0.movable) }
                        .onMove { from, to in
                            var ids = shown.map(\.id)
                            ids.move(fromOffsets: from, toOffset: to)
                            model.arrange(ids)
                        }
                    if shown.isEmpty { SettingsRemark(text: "No icons read yet.", theme: theme).settingsIconRow(first: true, last: true, theme: theme) }
                }
                if !hidden.isEmpty { SettingsIconKind(title: "Hidden", theme: theme) { ForEach(hidden) { row($0, in: hidden) } } }
            }
            SettingsIconFoot(note: "Drag to arrange. The icons move when this window closes; the pointer moves by itself for a moment while they do. "
                + "The order is kept, also when apps start again, and follows any icon you hold ⌘ and drag on the bar.", theme: theme) {
                SettingsSwitch(label: "Gather hidden icons at the left", isOn: Binding(get: { state.gatherHidden }, set: model.setGather), theme: theme)
                if !state.captureAllowed {
                    HStack {
                        SettingsWords(text: "Hidden icons show as app icons without Screen Recording.", theme: theme)
                        Spacer()
                        SettingsButton(title: "Allow…", theme: theme, action: model.allowCapture)
                    }
                }
            }
        }
    }

    private func row(_ item: SettingsItem, in all: [SettingsItem]) -> some View {
        SettingsIcon(item: item, theme: theme) { model.setHidden(item.id, !item.hidden) }
            .settingsIconRow(first: item.id == all.first?.id, last: item.id == all.last?.id, theme: theme)
    }
}

// MARK: Clock

private struct ClockPage: View {
    @ObservedObject var clock: ClockModel
    var theme: Theme

    var body: some View {
        SettingsPageBody(theme: theme) {
            SettingsGroup(title: "Clock", theme: theme) {
                HStack(spacing: 0) {
                    ForEach(ClockFace.allCases) { face in
                        Button { clock.face = face } label: { SettingsFace(face: face, chosen: face == clock.face, theme: theme) }
                            .buttonStyle(.plain)
                            .accessibilityLabel(face.name)
                            .accessibilityAddTraits(face == clock.face ? .isSelected : [])
                    }
                }
                .padding(.horizontal, theme.kit.settings.widens)
            }
            SettingsGroup(note: "From ten minutes before, the clock shows the minutes left in place of the date, with a button to join a video call.", theme: theme) {
                SettingsSwitch(label: "Count down to the next event", isOn: $clock.countsDown, theme: theme)
            }
            if let note = clock.access.note {
                SettingsGroup(title: "Calendars", theme: theme) {
                    SettingsAlert(text: note.text, symbol: note.symbol, theme: theme).foregroundStyle(.secondary)
                    if clock.access == .unasked { SettingsButton(title: "Show My Events…", theme: theme) { clock.ask() } }
                    if clock.access == .refused { SettingsButton(title: "Calendar Settings…", theme: theme) { clock.openPrivacySettings() } }
                }
            }
            ForEach(accounts, id: \.name) { account in
                SettingsGroup(title: account.name, dense: true, theme: theme) {
                    ForEach(account.calendars) { calendar in
                        SettingsSwitch(label: calendar.name, isOn: binding([calendar]), tint: calendar.color, theme: theme)
                    }
                } trailing: {
                    SettingsSwitch(label: "All of \(account.name)", isOn: binding(account.calendars), small: true, theme: theme)
                }
            }
        }
        .toggleStyle(.switch)
        .controlSize(.small)
    }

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
    var theme: Theme

    var body: some View {
        let tank = theme.kit.settings.tank
        SettingsPageBody(theme: theme) {
            if let tank { SettingsTank(version: updates.version, theme: theme).frame(height: tank) }
            if let login = model.state.login {
                SettingsGroup(title: "When You Log In", theme: theme) {
                    SettingsSwitch(label: "Open Meniscus", isOn: Binding(get: { login != .off }, set: model.setLogin), theme: theme)
                    if login == .refused {
                        SettingsLine(label: "It is turned off in System Settings.", theme: theme) {
                            SettingsButton(title: "Login Items…", theme: theme, action: LoginItem.openSettings)
                        }
                    }
                }
            }
            if let version = updates.version {
                SettingsGroup(
                    title: "Updates",
                    note: "It looks once a day on its own page on GitHub, and needs no sign-in for it. "
                        + "An update restarts Meniscus, so music in its player stops. The version before goes to the Trash.", theme: theme
                ) {
                    if tank == nil { SettingsLine(label: "This is Meniscus \(version)", theme: theme) { check } }
                    found
                } trailing: {
                    if tank != nil { check }
                }
            } else {
                SettingsGroup(title: "Updates", theme: theme) { SettingsRemark(text: "Only the packed app can update itself.", theme: theme) }
            }
        }
    }

    @ViewBuilder private var check: some View {
        if updates.state.isBusy { ProgressView().controlSize(.small) }
        SettingsButton(title: "Check Now", theme: theme) { updates.look(byHand: true) }.disabled(updates.state.isBusy)
    }

    @ViewBuilder private var found: some View {
        switch updates.state {
        case .unknown, .checking: EmptyView()
        case let .latest(time): SettingsRemark(text: "Nothing newer was out on \(time.formatted(.dateTime.day().month().hour().minute())).", theme: theme)
        case let .offered(release): offer(release)
        case let .installing(release): SettingsRemark(text: "Getting Meniscus \(release.version)…", theme: theme)
        case let .failed(reason, release):
            SettingsAlert(text: reason, theme: theme)
            if let release { offer(release) }
        }
    }

    @ViewBuilder private func offer(_ release: Release) -> some View {
        SettingsLine(label: "Meniscus \(release.version) is out", theme: theme) {
            SettingsButton(title: "Update and Restart", strong: true, theme: theme, action: updates.install)
        }
        if !release.notes.isEmpty { SettingsNews(notes: release.notes, theme: theme) }
    }
}

final class SettingsWindow: NSObject, NSWindowDelegate {
    let model = SettingsModel()
    private let clock: ClockModel
    private var window: NSWindow?
    private var colours: AnyCancellable?
    /// The app to give focus back to: going background-only again would leave it to chance.
    private var previous: NSRunningApplication?
    var onClose: () -> Void = {}
    var onResignKey: () -> Void = {}

    var isOpen: Bool { window != nil }
    /// Whether the event is for this window, not another of the app's, like the music card.
    func owns(_ event: NSEvent) -> Bool { window != nil && event.window === window }

    init(clock: ClockModel) { self.clock = clock }

    /// A window in the kit that is chosen now, not shown yet.
    @MainActor func make() -> NSWindow {
        model.opened = model.state.look
        let kit = model.theme.kit
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: kit.settings.window),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Meniscus"
        window.isReleasedWhenClosed = false
        let view = NSHostingView(rootView: SettingsView(model: model, clock: clock, updates: .shared))
        switch kit {
        case .standard: break
        case .liquid, .cut:
            // The page goes up under the title bar, whose buttons follow its colours.
            window.styleMask.insert(.fullSizeContentView)
            (window.titlebarAppearsTransparent, window.titleVisibility) = (true, .hidden)
            // Only for its height, which puts the buttons further in.
            (window.toolbar, window.toolbarStyle, window.titlebarSeparatorStyle) = (NSToolbar(), .unifiedCompact, .none)
            view.safeAreaRegions = []
            colours = model.$state.map(\.look).removeDuplicates().sink { [weak window] look in
                guard let window else { return }
                let theme = Theme(look.colours, style: .liquid)
                window.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
                window.backgroundColor = NSColor(Color(theme.panelFill))
            }
        }
        window.contentView = view
        if kit != .standard { window.setContentSize(kit.settings.window) }
        return window
    }

    @MainActor func show() {
        if window == nil {
            let window = make()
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

    func windowDidResignKey(_ notification: Notification) { onResignKey() }

    func windowWillClose(_ notification: Notification) {
        if NSColorPanel.sharedColorPanelExists { NSColorPanel.shared.close() }
        (window, colours) = (nil, nil)
        if let previous, !previous.isTerminated {
            NSApp.yieldActivation(to: previous)
            previous.activate(from: .current)
        }
        previous = nil
        NSApp.setActivationPolicy(.prohibited)
        onClose()
    }
}
