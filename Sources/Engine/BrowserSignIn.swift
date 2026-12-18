// Copies the YouTube sign-in out of the person's own browser, when they ask for it
// (docs/MUSIC.md §2). Reads that browser's files and never writes them. Cookie values and the
// key are never printed or saved; macOS asks the person before it gives the key out.

import AppKit
import BarModel
import SQLite3

public struct SignInBrowser: Equatable, Sendable {
    public let name: String
    let bundle: String
    /// Where its profiles are, in Application Support.
    let folder: String
    /// The Keychain item with the password its cookies are locked with.
    let item: String

    /// Only what was tried. Other browsers sign in on Google's page in the widget.
    static let known = [
        SignInBrowser(name: "Ardia", bundle: "com.ardia.browser", folder: "com.ardia.browser/Chromium", item: "Ardia Safe Storage"),
    ]

    /// The default browser, if its sign-in can be copied.
    public static var standard: SignInBrowser? {
        guard let app = NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://music.youtube.com/")!),
              let bundle = Bundle(url: app)?.bundleIdentifier else { return nil }
        return known.first { $0.bundle == bundle }
    }

    public static func named(_ name: String) -> SignInBrowser? { known.first { $0.name == name } }

    public struct Profile: Identifiable, Equatable, Sendable {
        /// Its folder.
        public let id: String
        /// What the person called it.
        public let name: String

        public init(id: String, name: String) { (self.id, self.name) = (id, name) }
    }

    public enum Trouble: Error, Equatable {
        /// The person, or macOS without asking, said no to the key.
        case refused
        case noKey, unreadable, signedOut
        /// The key didn't open the values: the browser keeps them another way now.
        case locked
    }

    private var home: URL { URL.applicationSupportDirectory.appending(path: folder) }

    /// The profiles that are signed in to YouTube, by the names of their cookies. Needs no key.
    public func signedIn() -> [Profile] {
        let state = (try? Data(contentsOf: home.appending(path: "Local State")))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        let known = (state?["profile"] as? [String: Any])?["info_cache"] as? [String: Any] ?? [:]
        return known.compactMap { id, info -> Profile? in
            guard let rows = try? rows(of: id), BrowserCookies.areSignedIn(rows.map(\.name)) else { return nil }
            return Profile(id: id, name: (info as? [String: Any])?["name"] as? String ?? id)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The key to the cookies. macOS may ask the person, and this waits for the answer, so never
    /// call it on the main thread.
    public func key() throws -> [UInt8] {
        let query: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: item, kSecReturnData: true,
                                      kSecMatchLimit: kSecMatchLimitOne]
        var found: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &found)
        if status == errSecItemNotFound { throw Trouble.noKey }
        guard status == errSecSuccess, let data = found as? Data else { throw Trouble.refused }
        guard let password = String(data: data, encoding: .utf8), let key = BrowserCookies.key(password: password) else { throw Trouble.noKey }
        return key
    }

    /// The key if macOS gives it without asking: the person chose Always Allow for this build.
    /// The newer ways to say so (LAContext) don't hold for this kind of Keychain item: macOS
    /// asked all the same on 2026-12-15.
    public func keyWithoutAsking() -> [UInt8]? {
        (Questions.self as KeychainQuestions.Type).allow(false)
        defer { (Questions.self as KeychainQuestions.Type).allow(true) }
        return try? key()
    }

    /// The sign-in of one profile, as it is now.
    public func cookies(of profile: String, key: [UInt8]) throws -> [BrowserCookie] {
        let rows = try rows(of: profile)
        guard BrowserCookies.areSignedIn(rows.map(\.name)) else { throw Trouble.signedOut }
        return try rows.map { row in
            guard let value = BrowserCookies.open(row.sealed, key: key, host: row.cookie.host, version: row.version) else { throw Trouble.locked }
            var cookie = row.cookie
            cookie.value = value
            return cookie
        }
    }

    /// Calls back on the main queue when the browser has written to a profile's cookies: any
    /// site's, about every half minute at most while it is in use. Nil if the file isn't there.
    public func watch(_ profile: String, _ changed: @escaping () -> Void) -> DispatchSourceFileSystemObject? {
        guard !profile.contains("/") else { return nil }
        let file = open(home.appending(path: profile).appending(path: "Cookies").path(percentEncoded: false), O_EVTONLY)
        guard file >= 0 else { return nil }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .extend, .delete, .rename], queue: .main)
        source.setEventHandler(handler: changed)
        source.setCancelHandler { close(file) }
        source.resume()
        return source
    }

    private struct Row {
        var cookie: BrowserCookie
        var sealed: Data
        var version: Int
        var name: String { cookie.name }
    }

    /// The sign-in's rows, values still locked. `profile` is a folder name, never a path.
    private func rows(of profile: String) throws -> [Row] {
        guard !profile.contains("/"), profile != ".." else { throw Trouble.unreadable }
        let file = home.appending(path: profile).appending(path: "Cookies")
        var base: OpaquePointer?
        defer { sqlite3_close(base) }
        guard FileManager.default.isReadableFile(atPath: file.path(percentEncoded: false)),
              sqlite3_open_v2(file.absoluteString + "?mode=ro", &base, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
        else { throw Trouble.unreadable }
        // The browser may be writing.
        sqlite3_busy_timeout(base, 2000)
        func each(_ query: String, _ body: (OpaquePointer?) -> Void) throws {
            var statement: OpaquePointer?
            defer { sqlite3_finalize(statement) }
            guard sqlite3_prepare_v2(base, query, -1, &statement, nil) == SQLITE_OK else { throw Trouble.unreadable }
            while true {
                let step = sqlite3_step(statement)
                if step == SQLITE_DONE { return }
                guard step == SQLITE_ROW else { throw Trouble.unreadable }
                body(statement)
            }
        }
        func text(_ statement: OpaquePointer?, _ column: Int32) -> String {
            sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
        }
        var version = 0, rows: [Row] = []
        try each("SELECT value FROM meta WHERE key = 'version'") { version = Int(text($0, 0)) ?? 0 }
        // A cookie with a top frame belongs to YouTube inside some other site.
        try each("""
        SELECT name, path, expires_utc, is_secure, is_httponly, samesite, encrypted_value FROM cookies
        WHERE host_key = '\(BrowserCookies.host)' AND top_frame_site_key = ''
        """) { row in
            let name = text(row, 0)
            guard BrowserCookies.isSignIn(name) else { return }
            let sealed = sqlite3_column_blob(row, 6).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(row, 6))) } ?? Data()
            rows.append(Row(cookie: BrowserCookie(
                host: BrowserCookies.host, name: name, value: "", path: text(row, 1),
                expires: BrowserCookies.date(sqlite3_column_int64(row, 2)), secure: sqlite3_column_int(row, 3) != 0,
                httpOnly: sqlite3_column_int(row, 4) != 0, sameSite: Int(sqlite3_column_int(row, 5))
            ), sealed: sealed, version: version))
        }
        return rows
    }
}

/// Whether the Keychain may ask the person. The call is an old one without a successor for this
/// kind of item; going through a protocol keeps its warning out of every build.
private protocol KeychainQuestions { static func allow(_ on: Bool) }
private enum Questions: KeychainQuestions {
    @available(macOS, deprecated: 10.10)
    static func allow(_ on: Bool) { SecKeychainSetUserInteractionAllowed(on) }
}
