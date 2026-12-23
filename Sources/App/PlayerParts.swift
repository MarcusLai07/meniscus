// The parts of the player (docs/THEMES.md), for its card and the strip above the site.

import BarModel
import SwiftUI

/// Sizes that go with how a theme draws the player.
struct PlayerMeasures {
    /// The card on the desktop, and its cover.
    var card: CGSize
    var cover: CGFloat
    var corner: CGFloat
    /// The song's title and its artist, on the card and on the strip.
    var title: CGFloat, artist: CGFloat, smallTitle: CGFloat, smallArtist: CGFloat
    /// How small the title may get where it says what is wrong, rather than being cut off.
    var shrink: CGFloat = 1
    /// The strip and the sound panel, with no site below.
    var sound: CGSize
}

extension Theme {
    /// The line round the player in a cut style, which its window and what is in it both draw.
    var playerEdge: (colour: RGBA, width: CGFloat)? { cut.map { $0.line > 0 ? (outline, 2) : (panelFill.mixed(with: text, 0.14), 1) } }

    var player: PlayerMeasures {
        switch kit {
        case .standard: PlayerMeasures(card: CGSize(width: 300, height: 126), cover: 52, corner: radius, title: 13, artist: 12, smallTitle: 12, smallArtist: 11, sound: CGSize(width: 420, height: 440))
        case .cut: PlayerMeasures(card: CGSize(width: 372, height: 120), cover: 92, corner: cut?.panel ?? 0, title: cut?.face == .compressed ? 15 : 16, artist: cut?.face == .compressed ? 12 : 13, smallTitle: 14, smallArtist: 12, shrink: 0.7, sound: CGSize(width: 420, height: 504))
        case .liquid: PlayerMeasures(card: CGSize(width: 372, height: 120), cover: 92, corner: 34, title: 17, artist: 13, smallTitle: 14, smallArtist: 12, shrink: 0.7, sound: CGSize(width: 420, height: 504))
        }
    }
}

/// Behind the card, the strip, the sound and signing in. The window cuts its corners.
struct PlayerBack: View {
    var theme: Theme
    /// The strip is one with the site under it.
    var isStrip = false
    var body: some View {
        ZStack {
            Color(theme.panelFill)
            // The window cuts its corners, and has no room for a shadow.
            if let cut = theme.cut, let edge = theme.playerEdge, !isStrip { RoundedRectangle(cornerRadius: cut.panel, style: .continuous).strokeBorder(Color(edge.colour), lineWidth: edge.width) }
        }
    }
}

/// What is on the card, and where.
struct PlayerCard<Cover: View, Titles: View, Progress: View, Tools: View, Transport: View, Browse: View>: View {
    var theme: Theme
    @ViewBuilder var cover: Cover
    @ViewBuilder var titles: Titles
    @ViewBuilder var progress: Progress
    /// Search and sound.
    @ViewBuilder var tools: Tools
    @ViewBuilder var transport: Transport
    @ViewBuilder var browse: Browse

    var body: some View {
        switch theme.kit {
        case .standard:
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    cover
                    VStack(alignment: .leading, spacing: 2) { titles }
                    Spacer(minLength: 0)
                }
                progress.padding(.top, 4)
                HStack(spacing: 0) {
                    tools
                    Spacer()
                    transport
                    Spacer()
                    // As wide as a button, so that Play stays in the middle.
                    Color.clear.frame(width: 30, height: 1)
                    browse
                }
            }
            .padding(EdgeInsets(top: 12, leading: 12, bottom: 8, trailing: 12))
        case .liquid, .cut:
            HStack(spacing: 14) {
                cover
                VStack(spacing: 8) {
                    HStack(alignment: .top, spacing: 0) {
                        // Together for VoiceOver too, as the whole column is: it would go along the rows.
                        VStack(alignment: .leading, spacing: 1) { titles }.padding(.top, 2).accessibilityElement(children: .contain)
                        Spacer(minLength: 4)
                        tools
                    }
                    HStack(spacing: 2) {
                        transport
                        progress.padding(.leading, 8).padding(.trailing, 4)
                        browse
                    }
                }
                .accessibilityElement(children: .contain)
            }
            .padding(14)
        }
    }
}

struct PlayerButton: View {
    var symbol: String
    /// For VoiceOver.
    var name: String
    /// Play and Pause, larger than the rest.
    var main = false
    /// What isn't about the song that plays stands back.
    var quiet = false
    var loading = false
    var theme: Theme
    var action: () -> Void

    var body: some View {
        Group {
            switch theme.kit {
            case .standard:
                Button(action: action) { icon.frame(width: main ? 36 : 30, height: 30).contentShape(Rectangle()) }
                    .buttonStyle(HoverButtonStyle(theme: theme))
            case .liquid, .cut:
                let size: CGFloat = main ? 36 : 28
                Button(action: action) {
                    icon.foregroundStyle(Color(main ? theme.onLiquid : quiet ? theme.secondaryText : theme.text)).frame(width: size, height: size)
                        .background { if main { theme.disc.fill(LinearGradient(colors: theme.liquid.prefix(2).map { Color($0) }, startPoint: .leading, endPoint: .trailing)) } }
                        .contentShape(Circle())
                }
                .buttonStyle(HoverButtonStyle(theme: theme, radius: size / 2, ink: main ? theme.onLiquid : nil))
            }
        }
        .accessibilityLabel(name)
    }

    @ViewBuilder private var spinner: some View {
        switch theme.kit {
        case .standard: ProgressView().controlSize(.small).tint(Color(theme.text))
        // macOS draws it light or dark, whatever the tint.
        case .liquid, .cut: ProgressView().controlSize(.small).environment(\.colorScheme, theme.onLiquid == RGBA(0x000000) ? .light : .dark)
        }
    }

    /// Of Play, and of the others.
    private var sizes: (main: Font, other: Font) {
        switch theme.kit {
        case .standard: (.system(size: 18), .system(size: 13, weight: .medium))
        case .liquid, .cut: (.system(size: 16, weight: .bold), .system(size: 14, weight: .semibold))
        }
    }

    @ViewBuilder private var icon: some View {
        if loading {
            spinner
        } else if main {
            Image(systemName: symbol).font(sizes.main).contentTransition(.symbolEffect(.replace))
        } else {
            Image(systemName: symbol).font(sizes.other)
        }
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
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    private var corner: CGFloat {
        switch theme.kit {
        case .standard: min(theme.radius, size * 0.16)
        case .liquid, .cut: theme.corner(size * 0.26)
        }
    }
}

/// How far the song is, 0 to 1. As wide as there is room.
struct SongProgress: View {
    var fraction: Double
    /// On the strip, where there is less room.
    var small = false
    var theme: Theme

    var body: some View {
        switch theme.kit {
        case .liquid, .cut: LiquidTube(level: fraction, theme: theme).frame(height: small ? 7 : 10)
        case .standard:
            GeometryReader { proxy in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(theme.text).opacity(0.16))
                    Capsule().fill(Color(theme.accent)).frame(width: max(proxy.size.width * fraction, fraction > 0 ? 3 : 0))
                }
            }
            .frame(height: 3)
        }
    }
}
