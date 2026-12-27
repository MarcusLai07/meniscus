// What a widget of the tray is (docs/WIDGETS.md). Each has a file of its own that says what it knows and how it draws that;
// where it shows, when it starts and what opens its card is the same for all, in `WidgetCenter.swift`.

import AppKit
import BarModel
import SwiftUI

/// What the app gives a widget.
struct WidgetHost {
    /// For its own settings, under keys that start with its kind: "weatherCity".
    var defaults: UserDefaults
    /// The events and the calendars chosen under Clock.
    var clock: ClockModel
    var openSettings: () -> Void = {}
    /// Closes the open card, whosever it is.
    var closeCard: () -> Void = {}
    /// Opens its own card where the widget is, on the display the pointer is on.
    var openCard: (WidgetKind) -> Void = { _ in }
}

/// What it is on the menu bar: a symbol, and a word or a number.
struct WidgetGlance: Equatable {
    var symbol: String
    var text: String?
    /// Several, side by side, in place of the symbol.
    var figures: [WidgetFigure] = []
}

/// One figure of a few: its name, how much, and how far that goes.
struct WidgetFigure: Equatable, Identifiable {
    var name: String
    /// The name where there is little room.
    var short: String?
    var value: String
    var level: Double?
    /// How far that is from good, 0 to 1; nil for what is neither good nor bad.
    var strain: Double?
    var id: String { name }
}

/// What a tile is drawn with: its colours, and its size.
struct TileLook {
    var theme: Theme
    /// The side of a tile. Everything in it is given as in a tile of 48 points.
    var side: CGFloat

    func size(_ points: CGFloat) -> CGFloat { points * side / 48 }
    func font(_ points: CGFloat, _ weight: Font.Weight = .regular) -> Font { theme.font(size(points), weight, digits: true) }
}

/// The base of every widget. Made when it is first asked for, on or off, so making one reads nothing and asks for nothing:
/// that begins with `start`.
@MainActor
class Widget: ObservableObject {
    let kind: WidgetKind
    let host: WidgetHost

    /// How wide its tile is while it has something to say, with tiles of 48 points; nil while it has nothing.
    @Published var live: CGFloat?
    /// How wide its quiet tile is where there is room, with tiles of 48 points; nil for a square.
    @Published var wide: CGFloat?
    /// What waits on the person, each under a name that stays the same while it does. A hidden dock comes up for a new one (docs/DOCK.md,
    /// "Hiding"), so this is for what somebody has to do something about, and not for news.
    @Published var waits: Set<String> = []
    /// On the tile's corner: a count, for something that waits.
    @Published var badge: String?
    @Published var glance: WidgetGlance
    /// Its card is open. Read faster then, and slower or not at all without.
    @Published private(set) var isOpen = false
    /// Which of its `WidgetKind.faces` the quiet tile and the bar show.
    @Published private(set) var face: String
    /// Between `start` and `stop`.
    private(set) var isOn = false
    /// It does something with its card closed that would end with the app.
    var goesOn: Bool { false }

    init(_ kind: WidgetKind, host: WidgetHost, symbol: String) {
        (self.kind, self.host) = (kind, host)
        glance = WidgetGlance(symbol: symbol)
        face = kind.face(stored: host.defaults.dictionary(forKey: "widgetFaces")?[kind.rawValue] as? String)
    }

    // MARK: For each widget to say

    /// Begin to read and to listen, and stop doing so.
    func start() {}
    func stop() {}
    /// The card came, or went.
    func opened() {}
    func closed() {}

    /// The quiet tile's content, in a square of `look.side`. What it lies on is drawn already.
    func tile(_ look: TileLook) -> AnyView { AnyView(TileSymbol(name: glance.symbol, look: look)) }
    /// The quiet one's as wide as `wide` says.
    func wideTile(_ look: TileLook) -> AnyView { tile(look) }
    /// The open one's, as wide as `live` says.
    func liveTile(_ look: TileLook) -> AnyView { tile(look) }
    /// A click on the open one. True if that did what it is there for, so that no card comes.
    func pressedLive() -> Bool { false }
    /// The card, without its back and the room around it. It is as high as it needs, so a list has an end.
    func card(_ theme: Theme) -> AnyView { AnyView(CardNote(symbol: glance.symbol, text: "Nothing here yet.", theme: theme)) }
    var cardWidth: CGFloat { 320 }
    /// Something in it is typed.
    var cardTakesKeys: Bool { false }
    /// What makes it open up, as the switch in Settings says it: "Open up during a call". Nil: it never does.
    var opensUp: String? { nil }
    /// Its lines in Settings, of the parts in `SettingsParts.swift`. Nil: none.
    func settings(_ theme: Theme) -> AnyView? { nil }
    /// Where it reads from and what it needs, in a sentence or two, under its settings.
    var note: String { "" }

    /// Made-up states to draw offscreen, by name: `swift run meniscus --panels DIR`.
    class func samples(_ host: WidgetHost) -> [(name: String, widget: Widget)] { [] }
    /// Tries its connection for real and says how it went, in counts, never in names or titles: `meniscus --check KIND`. It
    /// asks for no permission and changes nothing.
    class func check(_ host: WidgetHost) async -> [String] { ["nothing to check"] }

    /// Another face was chosen, or other degrees: what the tile and the bar say is to be said again.
    func faceChanged() {}

    // MARK: For the centre

    final func show(face: String) {
        guard face != self.face else { return }
        self.face = face
        faceChanged()
    }

    final func turn(on: Bool) {
        guard on != isOn else { return }
        isOn = on
        if on { start() } else {
            stop()
            (live, badge, waits) = (nil, nil, [])
        }
    }

    final func card(isOpen: Bool) {
        guard isOpen != self.isOpen else { return }
        self.isOpen = isOpen
        if isOpen { opened() } else { closed() }
    }
}
