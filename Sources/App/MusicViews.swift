// What we draw of the YouTube Music widget (docs/MUSIC.md): the card, the strip of controls
// above the site while browsing, and the pill in the menu bar.

import AppKit
import BarModel
import Engine
import SwiftUI

enum MusicAction {
    case toggle, next, previous, search, browse, fold
    case seek(Double)
    /// The card follows the pointer, with how far that has moved since the press.
    case drag(CGSize)
    case drop
    case look(MusicLook)
    case sound, soundClose, volume(Double), mute, equalizer(Equalizer), soundPermission
    case signIn, signInCopy(String), signInBrowser, signInHere, signInCancel, signOut
    case reload, settings, quit
}

/// Why nothing plays, and what helps.
enum MusicTrouble: Equatable {
    case offline, unreachable, stuck, signedOut

    var title: String {
        switch self {
        case .offline: "No internet connection"
        case .unreachable: "Couldn’t load YouTube Music"
        case .stuck: "The song didn’t start"
        case .signedOut: "Signed out"
        }
    }

    var advice: String { self == .signedOut ? "Open the player to sign in" : "Press Play to try again" }
}

final class MusicModel: ObservableObject {
    @Published var playback = Playback()
    @Published var cover: CGImage?
    @Published var theme: Theme = .classic
    @Published var look: MusicLook = .off
    @Published var browsing = false
    /// The page is on its way to the song asked for.
    @Published var loading = false
    /// Next and previous need a loaded page.
    @Published var awake = false
    @Published var trouble: MusicTrouble?
    /// 0 to 1.
    @Published var volume = 1.0
    @Published var equalizer = Equalizer()
    @Published var shaping = SoundShaper.State.off
    @Published var soundShown = false
    /// The choice of how to sign in, while it is shown.
    @Published var signIn: SignInOffer?
    /// The browser the sign-in was copied from.
    @Published var copiedSignIn: String?
    /// Nothing moves while nobody can see it.
    @Published var visible = true
    var hasSettings = true
    var act: (MusicAction) -> Void = { _ in }

    /// What the pill says: the song, or what is wrong.
    var line: String? { trouble?.title ?? playback.song?.title }
}

enum MusicSize {
    static let open = CGSize(width: 420, height: 640)
    static let strip: CGFloat = 64
}

// MARK: Card and strip

struct MusicView: View {
    @ObservedObject var model: MusicModel

    var body: some View {
        let theme = model.theme
        Group {
            if model.browsing { strip } else { card }
        }
        .foregroundStyle(Color(theme.text))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(PlayerBack(theme: theme, isStrip: model.browsing))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { model.act(.drag($0.translation)) }
            .onEnded { _ in model.act(.drop) })
        .contextMenu { MusicMenu(model: model) }
        .animation(Motion.spring, value: model.browsing)
    }

    private var card: some View {
        PlayerCard(theme: model.theme) {
            MusicCover(image: model.cover, theme: model.theme, size: model.theme.player.cover)
        } titles: {
            MusicTitles(model: model)
        } progress: {
            MusicProgress(model: model)
        } tools: {
            button("magnifyingglass", "Search", .search, quiet: true)
            button(speaker, "Volume and equalizer", .sound, quiet: true)
        } transport: {
            transport
        } browse: {
            button("chevron.down", "Browse YouTube Music", .browse, quiet: true)
        }
    }

    private var strip: some View {
        HStack(spacing: 10) {
            MusicCover(image: model.cover, theme: model.theme, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                MusicTitles(model: model, small: true)
                MusicProgress(model: model, small: true)
            }
            HStack(spacing: 0) {
                transport
                button(speaker, "Volume and equalizer", .sound, quiet: true)
            }
            button("chevron.up", "Close", .fold, quiet: true)
        }
        .padding(.horizontal, 12)
        .frame(height: MusicSize.strip)
    }

    private var speaker: String {
        model.volume == 0 ? "speaker.slash.fill" : model.volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"
    }

    @ViewBuilder private var transport: some View {
        button("backward.fill", "Previous", .previous, enabled: model.awake)
        PlayerButton(symbol: model.playback.playing ? "pause.fill" : "play.fill", name: model.playback.playing ? "Pause" : "Play", main: true,
                     loading: model.loading, theme: model.theme) { model.act(.toggle) }
        button("forward.fill", "Next", .next, enabled: model.awake)
    }

    private func button(_ symbol: String, _ name: String, _ action: MusicAction, enabled: Bool = true, quiet: Bool = false) -> some View {
        PlayerButton(symbol: symbol, name: name, quiet: quiet, theme: model.theme) { model.act(action) }
            .opacity(enabled ? 1 : 0.35)
            .disabled(!enabled)
            .help(name)
    }
}

struct MusicTitles: View {
    @ObservedObject var model: MusicModel
    var small = false

    var body: some View {
        let song = model.playback.song
        let title = model.line ?? "YouTube Music"
        let under = model.trouble?.advice ?? (model.playback.ad ? "Ad" : song?.artist ?? "Nothing played yet")
        let sizes = model.theme.player
        Text(title).font(model.theme.font(small ? sizes.smallTitle : sizes.title, .semibold)).lineLimit(1)
            .minimumScaleFactor(model.trouble == nil ? 1 : sizes.shrink)
        Text(under).font(model.theme.font(small ? sizes.smallArtist : sizes.artist)).foregroundStyle(Color(model.theme.secondaryText)).lineLimit(1)
    }
}

/// The line under the song. Click or drag it to move through the song. It steps once a second,
/// and only while the song plays where it can be seen.
struct MusicProgress: View {
    @ObservedObject var model: MusicModel
    var small = false
    @State private var dragged: Double?
    @Environment(\.moment) private var moment

    var body: some View {
        let seekable = model.awake && !model.playback.ad && (model.playback.song?.length ?? 0) > 0
        TimelineView(.animation(minimumInterval: 1, paused: !(model.playback.playing && model.visible))) { context in
            GeometryReader { proxy in
                let fraction = dragged ?? (model.playback.fraction(now: moment ?? (model.playback.playing ? Date() : context.date)))
                SongProgress(fraction: fraction, small: small, theme: model.theme)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { if seekable { dragged = min(max($0.location.x / proxy.size.width, 0), 1) } }
                        .onEnded { _ in
                            if let dragged { model.act(.seek(dragged)) }
                            dragged = nil
                        })
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

struct MusicMenu: View {
    @ObservedObject var model: MusicModel

    var body: some View {
        ForEach([(MusicLook.card, "Desktop Card"), (.pill, "Menu Bar Pill"), (.dock, "Dock"), (.off, "Off")], id: \.0) { look, name in
            Button { model.act(.look(look)) } label: {
                if model.look == look { Label(name, systemImage: "checkmark") } else { Text(name) }
            }
        }
        Divider()
        Button("Volume and Equalizer…") { model.act(.sound) }
        Button("Reload YouTube Music") { model.act(.reload) }
        if let browser = model.copiedSignIn {
            Button("Sign Out Here") { model.act(.signOut) }.help("\(browser) stays signed in")
        } else if let browser = SignInBrowser.standard {
            Button("Sign In with \(browser.name)…") { model.act(.signIn) }
        }
        if model.hasSettings { Button("Settings…") { model.act(.settings) } }
        Button("Quit Meniscus") { model.act(.quit) }
    }
}

// MARK: Pill

/// How the song lies on one bar; the song itself is the same on all of them.
final class SeatModel: ObservableObject {
    @Published private(set) var seat = Seat()
    /// The bar is there, and the song on it.
    @Published private(set) var seen = true

    func apply(_ next: Seat, seen: Bool = true) {
        if next != seat { seat = next }
        if seen != self.seen { self.seen = seen }
    }
}

struct MusicPillView: View {
    static let cover: CGFloat = 16
    static let button: CGFloat = 22
    static let longestTitle: CGFloat = 150
    private static let size: CGFloat = 12

    @ObservedObject var model: MusicModel
    @ObservedObject var place = SeatModel()
    /// The song was clicked, on this bar.
    var open: () -> Void

    /// The widths it can take on the bar, widest first: with the title, and without.
    static func widths(_ title: String?, _ theme: Theme) -> [CGFloat] {
        let small = 6 + cover + 2 + button + 2
        guard let title, !title.isEmpty else { return [small] }
        let text = min(theme.width(of: title, size).rounded(.up) + 1, longestTitle)
        return [small + 6 + text, small]
    }

    var body: some View {
        // On a field of its own, where the style has them.
        let theme = model.theme.cut?.meter == .field ? model.theme.onField(2).solid : model.theme
        GeometryReader { proxy in
            let small = Self.widths(nil, theme)[0]
            HStack(spacing: 0) {
                Button(action: open) {
                    HStack(spacing: 6) {
                        MusicCover(image: model.cover, theme: theme, size: Self.cover)
                        if proxy.size.width > small + 6, let title = model.line {
                            Text(title).font(theme.font(Self.size)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 2)
                    .frame(maxHeight: .infinity)
                    .reaching(up: place.seat.top)
                }
                .buttonStyle(.plain)
                .help(model.trouble.map { "\($0.title). \($0.advice)." } ?? model.playback.song.map { "\($0.title), \($0.artist)" } ?? "YouTube Music")
                .accessibilityLabel("YouTube Music")
                .accessibilityValue(model.line ?? "")
                Button { model.act(.toggle) } label: {
                    Image(systemName: model.loading ? "ellipsis" : model.playback.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 11))
                        .frame(width: Self.button)
                        .frame(maxHeight: .infinity)
                        .reaching(up: place.seat.top)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.playback.playing ? "Pause" : "Play")
            }
            .foregroundStyle(Color(theme.text))
            .legible(theme)
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            .background {
                ZStack {
                    Island(theme: theme, sides: place.seat.sides)
                    PieceLight(theme: theme, sides: place.seat.sides, strength: model.browsing ? 0.35 : 0)
                    SongLevel(playback: model.playback, seen: place.seen, theme: theme, sides: place.seat.sides)
                }
                .padding(.top, place.seat.top)
            }
            .contextMenu { MusicMenu(model: model) }
        }
        .animation(Motion.spring, value: model.browsing)
        .seated(place.seat, reaching: true)
    }
}
