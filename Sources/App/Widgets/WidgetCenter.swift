// Where each widget of the tray shows, which of them run, and the one card that is open (docs/WIDGETS.md).

import AppKit
import BarModel
import Combine
import Engine
import SwiftUI

/// What a card hangs from: a tile at the dock, or a part of the strip on the bar.
enum WidgetSpot {
    case dock(DockAnchor)
    case bar(CGRect, DisplayInfo)

    var display: DisplayInfo {
        switch self {
        case let .dock(anchor): anchor.display
        case let .bar(_, display): display
        }
    }

    /// How large a card can be there.
    var room: CGSize {
        switch self {
        case let .dock(anchor): anchor.room
        case let .bar(_, display): CGSize(width: display.frame.width - 12, height: display.frame.maxY - display.barRect.maxY - 18)
        }
    }

    func frame(_ size: CGSize) -> CGRect {
        switch self {
        case let .dock(anchor): return anchor.frame(size)
        case let .bar(part, display):
            let x = min(max(part.midX - size.width / 2, display.frame.minX + 6), display.frame.maxX - size.width - 6)
            return CGRect(x: x.rounded(), y: display.barRect.maxY + 6, width: size.width, height: size.height)
        }
    }
}

@MainActor
final class WidgetCenter: ObservableObject {
    /// One that isn't in it is off.
    @Published private(set) var places: [WidgetKind: WidgetPlace] = [:]
    @Published private(set) var order: [WidgetKind] = WidgetKind.allCases
    /// Those that never open up by themselves.
    @Published private(set) var quiet: Set<WidgetKind> = []
    /// Which side of the dock the tray is on.
    @Published private(set) var side = ShelfSide.right
    /// The degrees everything is written in.
    @Published private(set) var degrees = DegreeUnit.automatic
    /// Whose card is open, and on which display.
    @Published private(set) var open: (kind: WidgetKind, display: UInt32)?

    /// Only drawn, for pictures.
    private var isPictured = false
    /// Until the dock is on, what belongs there is on the bar.
    var isDockOn = false { didSet { if isDockOn != oldValue { follow() } } }
    var theme = Theme.classic {
        didSet {
            guard theme != oldValue else { return }
            close()
            changed()
        }
    }

    /// Those at the dock with something that waits on the person, and all of that.
    @Published private(set) var waiting: Set<WidgetKind> = []
    private(set) var waits: Set<String> = []
    var onWaits: () -> Void = {}

    private(set) var tray: [TrayTile] = []
    private(set) var strip: [WidgetStrip.Part] = []
    /// The tray or the strip has other tiles, or others widths.
    var onTray: () -> Void = {}
    var onStrip: () -> Void = {}
    /// A card is about to open: whatever else is open closes.
    var onOpen: () -> Void = {}
    /// It opened or closed: the dock stays up under it.
    var onCard: () -> Void = {}
    /// Where a widget is on a display, if it is there.
    var spot: (WidgetKind, UInt32) -> WidgetSpot? = { _, _ in nil }

    private(set) var host: WidgetHost
    private var made: [WidgetKind: Widget] = [:]
    /// Something is open, waits on the person, or goes on with its card closed.
    var isBusy: Bool { open != nil || !waits.isEmpty || made.values.contains(where: \.goesOn) }
    private var listening: [WidgetKind: AnyCancellable] = [:]
    private var isWaiting = false
    private let plain = DockPanel(takesKeys: false), typing = DockPanel(takesKeys: true)

    init(defaults: UserDefaults, clock: ClockModel) {
        host = WidgetHost(defaults: defaults, clock: clock)
        host.closeCard = { [weak self] in self?.close() }
        host.openCard = { [weak self] in self?.show($0) }
        for panel in [plain, typing] { panel.onDismiss = { [weak self] _ in MainActor.assumeIsolated { self?.close() } } }
    }

    func onSettings(_ open: @escaping (WidgetKind?) -> Void) {
        host.openSettings = { open(nil) }
        settings = open
    }
    /// Opens Settings at a widget's own page.
    private(set) var settings: (WidgetKind?) -> Void = { _ in }

    func widget(_ kind: WidgetKind) -> Widget {
        if let widget = made[kind] { return widget }
        let widget = kind.make(host)
        made[kind] = widget
        // What changed is there only after it has said so.
        listening[kind] = widget.objectWillChange.sink { [weak self] in MainActor.assumeIsolated { self?.wait() } }
        return widget
    }

    /// Put in by a picture, in place of the real one.
    func use(_ widget: Widget, at place: WidgetPlace) {
        isPictured = true
        (made[widget.kind], places[widget.kind]) = (widget, place)
        if place == .dock { isDockOn = true }
        changed()
    }

    // MARK: Settings

    func place(of kind: WidgetKind) -> WidgetPlace { places[kind] ?? .off }

    /// What is stored, which may have changed from outside. Starts and stops what that asks for.
    func read() {
        let defaults = host.defaults, stored = defaults.dictionary(forKey: "widgetPlaces") as? [String: String] ?? [:]
        let places = Dictionary(uniqueKeysWithValues: WidgetKind.allCases.compactMap { kind in stored[kind.rawValue].flatMap(WidgetPlace.init).map { (kind, $0) } })
        let order = Tray.order(stored: defaults.stringArray(forKey: "widgetOrder") ?? [])
        let quiet = Set((defaults.stringArray(forKey: "widgetsQuiet") ?? []).compactMap(WidgetKind.init))
        let side = defaults.string(forKey: "traySide").flatMap(ShelfSide.init) ?? .right
        if places != self.places { self.places = places }
        if order != self.order { self.order = order }
        if quiet != self.quiet { self.quiet = quiet }
        let turned = side != self.side
        if turned { self.side = side }
        let faces = defaults.dictionary(forKey: "widgetFaces") as? [String: String] ?? [:]
        for (kind, widget) in made { widget.show(face: kind.face(stored: faces[kind.rawValue])) }
        let degrees = DegreeUnit(stored: defaults.string(forKey: Degrees.key))
        if degrees != self.degrees {
            self.degrees = degrees
            for (kind, widget) in made where kind.showsDegrees {
                widget.objectWillChange.send()
                widget.faceChanged()
            }
        }
        follow()
        if turned { onTray() }
    }

    func put(_ kind: WidgetKind, _ place: WidgetPlace) {
        var stored = host.defaults.dictionary(forKey: "widgetPlaces") as? [String: String] ?? [:]
        stored[kind.rawValue] = place.rawValue
        host.defaults.set(stored, forKey: "widgetPlaces")
        read()
    }

    func set(_ kind: WidgetKind, opensUp: Bool) {
        let quiet = opensUp ? quiet.subtracting([kind]) : quiet.union([kind])
        host.defaults.set(quiet.map(\.rawValue).sorted(), forKey: "widgetsQuiet")
        read()
    }

    func set(_ kind: WidgetKind, face: String) {
        var stored = host.defaults.dictionary(forKey: "widgetFaces") as? [String: String] ?? [:]
        stored[kind.rawValue] = face
        host.defaults.set(stored, forKey: "widgetFaces")
        read()
    }

    func set(degrees: DegreeUnit) {
        host.defaults.set(degrees.rawValue, forKey: Degrees.key)
        read()
    }

    func set(side: ShelfSide) {
        host.defaults.set(side.rawValue, forKey: "traySide")
        read()
    }

    /// One place along, past those that are elsewhere.
    func move(_ kind: WidgetKind, by step: Int) {
        let beside = order.filter { place(of: $0) == place(of: kind) }
        guard let at = beside.firstIndex(of: kind), beside.indices.contains(at + step), let from = order.firstIndex(of: kind), let to = order.firstIndex(of: beside[at + step]) else { return }
        var next = order
        next.swapAt(from, to)
        host.defaults.set(next.map(\.rawValue), forKey: "widgetOrder")
        read()
    }

    // MARK: What shows

    private func follow() {
        // Drawn as it is: nothing is started, so nothing real is read.
        for kind in isPictured ? [] : WidgetKind.allCases {
            let on = place(of: kind) != .off
            if on || made[kind] != nil { widget(kind).turn(on: on) }
        }
        changed()
    }

    private func wait() {
        guard !isWaiting else { return }
        isWaiting = true
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated {
            self?.isWaiting = false
            self?.changed()
        } }
    }

    private func changed() {
        let atDock = order.filter { place(of: $0) == .dock && isDockOn }, onBar = order.filter { place(of: $0) == .bar || place(of: $0) == .dock && !isDockOn }
        var live: [WidgetKind: CGFloat] = [:], wide: [WidgetKind: CGFloat] = [:]
        for kind in atDock { wide[kind] = widget(kind).wide }
        for kind in atDock where !quiet.contains(kind) { live[kind] = widget(kind).live }
        let asking = atDock.filter { !quiet.contains($0) && !widget($0).waits.isEmpty }
        let waits = Set(asking.flatMap { kind in widget(kind).waits.map { "\(kind.rawValue) \($0)" } })
        if Set(asking) != waiting { waiting = Set(asking) }
        let tray = Tray.tiles(atDock, live: live, wide: wide, waiting: waiting), strip = onBar.map { WidgetStrip.Part($0, widget($0).glance, theme) }
        if tray != self.tray {
            self.tray = tray
            onTray()
        }
        if strip != self.strip {
            self.strip = strip
            onStrip()
        }
        settle()
        // Last: the dock comes up with its tray as it is now.
        if waits != self.waits {
            self.waits = waits
            onWaits()
        }
    }

    /// For the end of the program.
    func stop() {
        close()
        made.values.forEach { $0.turn(on: false) }
    }

    // MARK: The card

    private func panel(_ kind: WidgetKind) -> DockPanel { widget(kind).cardTakesKeys ? typing : plain }

    func toggle(_ kind: WidgetKind, on display: UInt32) {
        if let open, open == (kind, display) { return close() }
        // Opened up, its tile may be for something else than the card.
        if tray.contains(where: { $0.kind == kind && $0.live != nil }), widget(kind).pressedLive() { return close() }
        guard let spot = spot(kind, display) else { return }
        // Closes this one's too, by way of the app.
        onOpen()
        close()
        let widget = widget(kind)
        widget.card(isOpen: true)
        open = (kind, display)
        let card = WidgetCard(widget: widget, theme: theme.solid) { [weak self] height in self?.fit(height) }
        panel(kind).open(card, at: spot.frame(DockPanel.size(card, width: widget.cardWidth, in: spot.room)))
        onCard()
    }

    /// Asked for by the widget itself, or a hotkey: on the display the pointer is on, or else where it is.
    private func show(_ kind: WidgetKind) {
        let pointer = Geometry.global(CGRect(origin: NSEvent.mouseLocation, size: .zero)).origin
        let displays = NSScreen.screens.map { (id: Geometry.id(of: $0), frame: Geometry.global($0.frame)) }.sorted { one, _ in one.frame.contains(pointer) }
        guard open?.kind != kind, let display = displays.first(where: { spot(kind, $0.id) != nil }) else { return }
        toggle(kind, on: display.id)
    }

    func close() {
        guard let open else { return }
        self.open = nil
        panel(open.kind).close()
        widget(open.kind).card(isOpen: false)
        onCard()
    }

    /// What is in the card has another height.
    private func fit(_ height: CGFloat) {
        guard let open, let spot = spot(open.kind, open.display), let frame = panel(open.kind).frame else { return }
        let size = CGSize(width: frame.width, height: min(height.rounded(.up), spot.room.height))
        if spot.frame(size) != frame { panel(open.kind).move(to: spot.frame(size)) }
    }

    /// What it hangs from moved, or is gone.
    func settle() {
        guard let open, let frame = panel(open.kind).frame else { return }
        guard let spot = spot(open.kind, open.display) else { return close() }
        if spot.frame(frame.size) != frame { panel(open.kind).move(to: spot.frame(frame.size)) }
    }
}

/// A widget's card on its back.
struct WidgetCard: View {
    @ObservedObject var widget: Widget
    var theme: Theme
    var onHeight: (CGFloat) -> Void = { _ in }
    private var edge: CGFloat { theme.kit == .liquid ? 16 : 14 }

    var body: some View {
        widget.card(theme)
            .padding(theme.cut != nil ? theme.room : EdgeInsets(top: edge, leading: edge, bottom: edge, trailing: edge))
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onHeight($0) }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .foregroundStyle(Color(theme.text))
            .panelBack(theme)
            // For what macOS draws itself, as a cursor in a field.
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }
}
