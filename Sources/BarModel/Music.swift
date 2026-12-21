// The YouTube Music widget's rules (docs/MUSIC.md): what plays and where it is, what to bring
// back after the page was unloaded, when to unload it, which addresses stay inside it, and
// where the card sits. Pure.

import CoreGraphics
import Foundation

/// Where the player shows. One at a time: there is one page, so one place to browse it.
public enum MusicLook: String, CaseIterable, Codable, Sendable {
    case off, card, pill
    /// A capsule beside the dock (docs/DOCK.md, "Widgets at the dock").
    case dock

    /// Its player hangs from what was clicked: under the pill, or above the capsule at the dock.
    public var hangs: Bool { self == .pill || self == .dock }
}

public struct Song: Codable, Hashable, Sendable {
    public var title: String
    public var artist: String
    public var cover: URL?
    /// In seconds; 0 while it isn't known.
    public var length: TimeInterval

    public init(title: String, artist: String, cover: URL? = nil, length: TimeInterval = 0) {
        self.title = title
        self.artist = artist
        self.cover = cover
        self.length = length
    }
}

/// What the page last said, and when. The position between two reports is worked out here, so
/// the page needs to report only now and then.
public struct Playback: Hashable, Sendable {
    public var song: Song?
    public var playing: Bool
    /// An ad is playing. The song shown stays the one before or after it, and stands still.
    public var ad: Bool
    public var position: TimeInterval
    public var at: Date

    public init(song: Song? = nil, playing: Bool = false, ad: Bool = false, position: TimeInterval = 0, at: Date = .distantPast) {
        self.song = song
        self.playing = playing
        self.ad = ad
        self.position = position
        self.at = at
    }

    public func position(now: Date) -> TimeInterval {
        let moved = playing && !ad ? max(now.timeIntervalSince(at), 0) : 0
        let length = song?.length ?? 0
        let position = max(position + moved, 0)
        return length > 0 ? min(position, length) : position
    }

    /// 0 to 1, or 0 while the length isn't known.
    public func fraction(now: Date) -> Double {
        guard let length = song?.length, length > 0 else { return 0 }
        return position(now: now) / length
    }

    /// The same moment with playing switched, for showing a press at once.
    public func switched(playing: Bool, now: Date) -> Playback {
        var next = self
        next.position = position(now: now)
        next.at = now
        next.playing = playing
        return next
    }
}

/// Enough to come back to a song once the page is gone, kept between launches.
public struct Resume: Codable, Hashable, Sendable {
    public var song: Song
    public var video: String
    public var list: String?
    public var position: TimeInterval

    public init(song: Song, video: String, list: String? = nil, position: TimeInterval) {
        self.song = song
        self.video = video
        self.list = list
        self.position = position
    }

    /// Where to start again. A song that was about to end starts over.
    public var start: TimeInterval {
        song.length > 0 && position > song.length - 5 ? 0 : max(position, 0)
    }
}

/// The page grows while it sits paused, so it is unloaded once nothing has played and nobody
/// has browsed for a while.
public struct MusicSleep: Hashable, Sendable {
    public var after: TimeInterval
    public private(set) var idleSince: Date?

    public init(after: TimeInterval = 600) { self.after = after }

    public mutating func note(busy: Bool, now: Date) {
        if busy { idleSince = nil } else if idleSince == nil { idleSince = now }
    }

    public var due: Date? { idleSince.map { $0.addingTimeInterval(after) } }
}

public enum MusicSite {
    public static let home = URL(string: "https://music.youtube.com/")!

    public static func watch(video: String, list: String?) -> URL {
        var parts = URLComponents(string: "https://music.youtube.com/watch")!
        parts.queryItems = [URLQueryItem(name: "v", value: video)] + (list.map { [URLQueryItem(name: "list", value: $0)] } ?? [])
        return parts.url ?? home
    }

    /// Google's sign-in page, leading back to the player. The site's own link is used when there is one.
    public static let signIn: URL = {
        var back = URLComponents(string: "https://www.youtube.com/signin")!
        back.queryItems = [URLQueryItem(name: "action_handle_signin", value: "true"), URLQueryItem(name: "next", value: home.absoluteString)]
        var parts = URLComponents(string: "https://accounts.google.com/ServiceLogin")!
        parts.queryItems = [URLQueryItem(name: "service", value: "youtube"), URLQueryItem(name: "continue", value: back.string)]
        return parts.url ?? home
    }()

    /// Google's sign-in, in any country.
    public static func isSignIn(_ url: URL) -> Bool {
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        return (host == "accounts.google.com" || isCountrySignIn(host)) && !isSignOut(url)
    }

    /// Addresses that end the sign-in itself, everywhere it is used.
    public static func isSignOut(_ url: URL) -> Bool {
        guard let host = url.host()?.lowercased(), url.path().lowercased().hasPrefix("/logout") else { return false }
        return host == "youtube.com" || host.hasSuffix(".youtube.com") || host.hasPrefix("accounts.google.")
    }

    /// True for the player itself.
    public static func isMusic(_ url: URL?) -> Bool {
        url?.scheme == "https" && url?.host()?.lowercased() == "music.youtube.com"
    }

    /// Whether a page opens inside the widget. Only YouTube Music and what signing in passes
    /// through; everything else goes to the person's own browser.
    public static func staysInside(_ url: URL) -> Bool {
        if url.absoluteString == "about:blank" { return true }
        guard url.scheme == "https", let host = url.host()?.lowercased() else { return false }
        let inside: Set = ["music.youtube.com", "accounts.youtube.com", "accounts.google.com", "consent.youtube.com",
                           "consent.google.com", "myaccount.google.com", "gds.google.com"]
        if inside.contains(host) { return true }
        if host == "www.youtube.com" || host == "youtube.com" { return url.path().hasPrefix("/signin") }
        return isCountrySignIn(host)
    }

    /// Signing in can pass through a country's own address, such as accounts.google.de or
    /// accounts.google.com.my; accounts.google.example.com is somebody else's.
    private static func isCountrySignIn(_ host: String) -> Bool {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count == 3 || labels.count == 4, labels[0] == "accounts", labels[1] == "google",
              labels.last?.count == 2 else { return false }
        return labels.count == 3 || labels[2] == "com" || labels[2] == "co"
    }
}

/// Where the card sits: a display, and how far from its top left corner.
public struct CardPlace: Codable, Hashable, Sendable {
    public var display: String
    public var x: CGFloat
    public var y: CGFloat

    public init(display: String, x: CGFloat, y: CGFloat) {
        self.display = display
        self.x = x
        self.y = y
    }

    /// `display` is a display's frame with a top-left origin; the result is kept inside
    /// `usable`, the part the menu bar and the Dock leave free.
    public static func frame(x: CGFloat, y: CGFloat, size: CGSize, display: CGRect, usable: CGRect, margin: CGFloat = 8) -> CGRect {
        let room = usable.insetBy(dx: margin, dy: margin)
        let left = min(max(display.minX + x, room.minX), max(room.maxX - size.width, room.minX))
        let top = min(max(display.minY + y, room.minY), max(room.maxY - size.height, room.minY))
        return CGRect(x: left.rounded(), y: top.rounded(), width: size.width, height: size.height)
    }
}
