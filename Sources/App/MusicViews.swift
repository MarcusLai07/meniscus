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
    case sound, soundClose, volume(Double), equalizer(Equalizer), soundPermission
    case signIn, signInCopy(String), signInBrowser, signInHere, signInCancel, signOut
    case reload, settings, quit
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
    @Published var trouble: String?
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
}

enum MusicSize {
    static let card = CGSize(width: 300, height: 126)
    static let open = CGSize(width: 420, height: 640)
    static let strip: CGFloat = 64
    /// The strip and the sound panel, with no site below.
    static let sound = CGSize(width: 420, height: 440)
    static let cover: CGFloat = 52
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
        .background(Color(theme.panelFill))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { model.act(.drag($0.translation)) }
            .onEnded { _ in model.act(.drop) })
        .contextMenu { MusicMenu(model: model) }
        .animation(Motion.spring, value: model.browsing)
    }

    private var card: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                MusicCover(image: model.cover, theme: model.theme, size: MusicSize.cover)
                VStack(alignment: .leading, spacing: 2) { MusicTitles(model: model) }
                Spacer(minLength: 0)
            }
            MusicProgress(model: model).padding(.top, 4)
            HStack(spacing: 0) {
                button("magnifyingglass", "Search", .search)
                button(speaker, "Volume and equalizer", .sound)
                Spacer()
                transport
                Spacer()
                // As wide as a button, so that Play stays in the middle.
                Color.clear.frame(width: 30, height: 1)
                button("chevron.down", "Browse YouTube Music", .browse)
            }
        }
        .padding(EdgeInsets(top: 12, leading: 12, bottom: 8, trailing: 12))
    }

    private var strip: some View {
        HStack(spacing: 10) {
            MusicCover(image: model.cover, theme: model.theme, size: 40)
            VStack(alignment: .leading, spacing: 0) {
                MusicTitles(model: model, small: true)
                MusicProgress(model: model)
            }
            HStack(spacing: 0) {
                transport
                button(speaker, "Volume and equalizer", .sound)
            }
            button("chevron.up", "Close", .fold)
        }
        .padding(.horizontal, 12)
        .frame(height: MusicSize.strip)
    }

    private var speaker: String {
        model.volume == 0 ? "speaker.slash.fill" : model.volume < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.2.fill"
    }

    @ViewBuilder private var transport: some View {
        button("backward.fill", "Previous", .previous, enabled: model.awake)
        Button { model.act(.toggle) } label: {
            ZStack {
                if model.loading {
                    ProgressView().controlSize(.small).tint(Color(model.theme.text))
                } else {
                    Image(systemName: model.playback.playing ? "pause.fill" : "play.fill").font(.system(size: 18))
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            .frame(width: 36, height: 30)
            .contentShape(Rectangle())
        }
        .buttonStyle(MusicButtonStyle(theme: model.theme))
        .accessibilityLabel(model.playback.playing ? "Pause" : "Play")
        button("forward.fill", "Next", .next, enabled: model.awake)
    }

    private func button(_ symbol: String, _ name: String, _ action: MusicAction, enabled: Bool = true) -> some View {
        Button { model.act(action) } label: {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: 30, height: 30)
                .contentShape(Rectangle())
        }
        .buttonStyle(MusicButtonStyle(theme: model.theme))
        .opacity(enabled ? 1 : 0.35)
        .disabled(!enabled)
        .help(name)
        .accessibilityLabel(name)
    }
}

struct MusicButtonStyle: ButtonStyle {
    var theme: Theme
    func makeBody(configuration: Configuration) -> some View { Label(configuration: configuration, theme: theme) }

    private struct Label: View {
        var configuration: Configuration
        var theme: Theme
        @State private var over = false

        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: min(theme.radius, 8), style: .continuous)
                    .fill(Color(theme.text).opacity(configuration.isPressed ? 0.2 : over ? 0.1 : 0)))
                .onHover { over = $0 }
                .animation(Motion.spring, value: over)
        }
    }
}

struct MusicTitles: View {
    @ObservedObject var model: MusicModel
    var small = false

    var body: some View {
        let song = model.playback.song
        let title = model.trouble ?? song?.title ?? "YouTube Music"
        let under = model.trouble != nil ? "Press Play to try again" : model.playback.ad ? "Ad" : song?.artist ?? "Nothing played yet"
        Text(title).font(.system(size: small ? 12 : 13, weight: .semibold)).lineLimit(1)
        Text(under).font(.system(size: small ? 11 : 12)).foregroundStyle(Color(model.theme.secondaryText)).lineLimit(1)
    }
}

struct MusicCover: View {
    var image: CGImage?
    var theme: Theme
    var size: CGFloat

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).scaledToFill()
            } else {
                Color(theme.text).opacity(0.08)
                Image(systemName: "music.note").font(.system(size: size * 0.4)).foregroundStyle(Color(theme.accent))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: min(theme.radius, size * 0.16), style: .continuous))
    }
}

/// The line under the song. Click or drag it to move through the song. It steps once a second,
/// and only while the song plays where it can be seen.
struct MusicProgress: View {
    @ObservedObject var model: MusicModel
    @State private var dragged: Double?

    var body: some View {
        let seekable = model.awake && !model.playback.ad && (model.playback.song?.length ?? 0) > 0
        TimelineView(.animation(minimumInterval: 1, paused: !(model.playback.playing && model.visible))) { context in
            GeometryReader { proxy in
                let fraction = dragged ?? (model.playback.fraction(now: model.playback.playing ? Date() : context.date))
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(model.theme.text).opacity(0.16))
                    Capsule().fill(Color(model.theme.accent)).frame(width: max(proxy.size.width * fraction, fraction > 0 ? 3 : 0))
                }
                .frame(height: 3)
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
        ForEach([(MusicLook.card, "Desktop Card"), (.pill, "Menu Bar Pill"), (.off, "Off")], id: \.0) { look, name in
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
        Button("Quit menubar-fluid") { model.act(.quit) }
    }
}

// MARK: Pill

struct MusicPillView: View {
    static let cover: CGFloat = 16
    static let button: CGFloat = 22
    static let longestTitle: CGFloat = 150
    private static let font = NSFont.systemFont(ofSize: 12)

    @ObservedObject var model: MusicModel
    /// The song was clicked, on this bar.
    var open: () -> Void

    /// The widths it can take on the bar, widest first: with the title, and without.
    static func widths(_ song: Song?) -> [CGFloat] {
        let small = 6 + cover + 2 + button + 2
        guard let title = song?.title, !title.isEmpty else { return [small] }
        let text = min((title as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 1, longestTitle)
        return [small + 6 + text, small]
    }

    var body: some View {
        let theme = model.theme
        GeometryReader { proxy in
            let radius = min(theme.radius, proxy.size.height / 2)
            let small = Self.widths(nil)[0]
            HStack(spacing: 0) {
                Button(action: open) {
                    HStack(spacing: 6) {
                        MusicCover(image: model.cover, theme: theme, size: Self.cover)
                        if proxy.size.width > small + 6, let title = model.playback.song?.title {
                            Text(title).font(Font(Self.font)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .padding(.leading, 6)
                    .padding(.trailing, 2)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("YouTube Music")
                Button { model.act(.toggle) } label: {
                    Image(systemName: model.loading ? "ellipsis" : model.playback.playing ? "pause.fill" : "play.fill")
                        .font(.system(size: 11))
                        .frame(width: Self.button)
                        .frame(maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.playback.playing ? "Pause" : "Play")
            }
            .foregroundStyle(Color(theme.text))
            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(Color(model.browsing ? theme.accent : theme.pillFill).opacity(model.browsing ? 0.35 : 1)))
            .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(theme.pillFill)))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(Color(theme.pillStroke ?? RGBA(0, alpha: 0)), lineWidth: 1))
            .contextMenu { MusicMenu(model: model) }
        }
        .animation(Motion.spring, value: model.browsing)
    }
}
