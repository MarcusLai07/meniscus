// The app's own releases (docs/UPDATES.md): which is newer, what GitHub says about the latest, and when to look again.

import Foundation

/// 0.10.0 is newer than 0.9.2. Anything but numbers between dots is no version.
public struct Version: Comparable, CustomStringConvertible, Sendable {
    private let parts: [Int]

    public init?(_ text: String) {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { part in
            part.allSatisfy { ("0" ... "9").contains($0) } ? Int(part) : nil
        }
        guard (1 ... 4).contains(parts.count), !parts.contains(nil) else { return nil }
        self.parts = parts.compactMap { $0 }
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    private func part(_ index: Int) -> Int { index < parts.count ? parts[index] : 0 }

    public static func == (a: Version, b: Version) -> Bool { (0 ..< 4).allSatisfy { a.part($0) == b.part($0) } }
    public static func < (a: Version, b: Version) -> Bool {
        for index in 0 ..< 4 where a.part(index) != b.part(index) { return a.part(index) < b.part(index) }
        return false
    }
}

public struct Release: Equatable, Sendable {
    public var version: Version
    /// Markdown.
    public var notes: String
    /// Where GitHub hands out the zip to someone signed in.
    public var zip: URL
    public var size: Int
    /// SHA-256, 64 small hexadecimal digits.
    public var digest: String

    public init(version: Version, notes: String, zip: URL, size: Int, digest: String) {
        (self.version, self.notes, self.zip, self.size, self.digest) = (version, notes, zip, size, digest)
    }

    /// What GitHub says about the latest release; nil if it isn't one to install.
    public init?(github data: Data) {
        struct Asset: Decodable {
            var name: String
            var url: URL
            var size: Int
            var digest: String?
        }
        struct Answer: Decodable {
            var tag_name: String
            var body: String?
            var draft: Bool
            var prerelease: Bool
            var assets: [Asset]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data), !answer.draft, !answer.prerelease,
              answer.tag_name.hasPrefix("v"), let version = Version(String(answer.tag_name.dropFirst())),
              let asset = answer.assets.first(where: { $0.name == "Meniscus-\(version).zip" }),
              asset.url.scheme == "https", asset.url.host() == Self.host, asset.size > 0,
              let digest = asset.digest?.lowercased(), digest.wholeMatch(of: /sha256:[0-9a-f]{64}/) != nil else { return nil }
        self.init(version: version, notes: answer.body ?? "", zip: asset.url, size: asset.size, digest: String(digest.dropFirst(7)))
    }

    /// The only place that is told who asks.
    public static let host = "api.github.com"

    /// Once a day. A clock that was set back counts as due, or the next look could be years away.
    public static func isDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return !(0 ..< 86400).contains(now.timeIntervalSince(last))
    }
}

/// What is known about a newer version.
public enum UpdateState: Equatable, Sendable {
    case unknown
    case checking
    /// Nothing newer was out at that time.
    case latest(Date)
    case offered(Release)
    case installing(Release)
    /// Why, in words for the person, and the release if it was one that failed to install.
    case failed(String, Release?)

    /// The release to install at a click.
    public var offer: Release? {
        switch self {
        case let .offered(release): release
        case let .failed(_, release): release
        default: nil
        }
    }

    public var isBusy: Bool {
        switch self {
        case .checking, .installing: true
        default: false
        }
    }

    /// After a look. One that failed by itself says nothing, and takes nothing back that was known.
    public func after(_ found: Result<Release, Error>, running: Version, byHand: Bool, now: Date) -> UpdateState {
        switch found {
        case let .success(release) where release.version > running: .offered(release)
        case .success: .latest(now)
        case let .failure(error): byHand ? .failed(error.localizedDescription, offer) : self
        }
    }
}
