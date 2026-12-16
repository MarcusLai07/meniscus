// Gets the app's own releases from its private repository, checks one and puts it in this copy's place (docs/UPDATES.md).

import BarModel
import CryptoKit
import Foundation
import Security

public struct Updater: Sendable {
    /// Says what went wrong in words for the person.
    public struct Trouble: LocalizedError {
        public var errorDescription: String?
        init(_ words: String) { errorDescription = words }
    }

    private static let owner = "MarcusLai07", repository = "MarcusLai07/meniscus"
    private static let name = "Meniscus.app"

    /// This copy, if it can be replaced at all: a bare program can't.
    public let app: URL
    private let id: String
    public let version: Version

    public init?(bundle: Bundle = .main) {
        guard let id = bundle.bundleIdentifier, bundle.bundleURL.pathExtension == "app",
              let version = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String).flatMap({ Version($0) }) else { return nil }
        (app, self.id, self.version) = (bundle.bundleURL, id, version)
    }

    // MARK: Looking

    /// The latest release, newer or not.
    public func latest() async throws -> Release {
        let url = URL(string: "https://\(Release.host)/repos/\(Self.repository)/releases/latest")!
        let token = try await Self.signIn(), session = Self.session()
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: Self.request(url, accept: "application/vnd.github+json", token: token))
        switch (response as? HTTPURLResponse)?.statusCode {
        case 200:
            guard let release = Release(github: data) else { throw Trouble("The latest release has no download that can be checked.") }
            return release
        // What GitHub says about a private repository to anyone who may not see it.
        case 404: throw Trouble("GitHub shows no releases to \(Self.owner).")
        case 401: throw Trouble("GitHub didn’t accept the GitHub CLI’s sign-in. Sign in again with: gh auth login")
        case let code: throw Trouble("GitHub answered with error \(code ?? 0).")
        }
    }

    // MARK: Installing

    /// Downloads and checks the release, then swaps this copy for it. Until the swap nothing is changed.
    public func install(_ release: Release) async throws {
        guard release.version > version else { throw Trouble("Version \(release.version) isn’t newer than this one.") }
        guard !app.path.contains("/AppTranslocation/") else {
            throw Trouble("macOS runs this copy from a hidden place. Move Meniscus to Applications, open it there, and try again.")
        }
        guard FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path) else {
            throw Trouble("Meniscus may not change the folder it is in.")
        }
        let own = try Self.ownRequirement()
        // On the disk the app is on, so that the swap is only a change of name.
        let work = try FileManager.default.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let zip = work.appending(path: "download.zip"), unpacked = work.appending(path: "unpacked")

        try await download(release, to: zip)
        try await Task.detached(priority: .userInitiated) {
            try Self.check(zip, is: release)
            guard try Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path], seconds: 60) != nil else { throw Trouble("The download can’t be unpacked.") }
            let new = unpacked.appending(path: Self.name)
            try check(new, is: release, signedLike: own)
            try swap(for: new)
        }.value
    }

    private func download(_ release: Release, to zip: URL) async throws {
        let token = try await Self.signIn(), session = Self.session()
        defer { session.finishTasksAndInvalidate() }
        let (file, response) = try await session.download(for: Self.request(release.zip, accept: "application/octet-stream", token: token))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Trouble("GitHub didn’t hand out the download.") }
        try FileManager.default.moveItem(at: file, to: zip)
    }

    private static func check(_ zip: URL, is release: Release) throws {
        let data = try Data(contentsOf: zip, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard data.count == release.size, digest == release.digest else { throw Trouble("The download isn’t what GitHub says it should be.") }
    }

    private func check(_ new: URL, is release: Release, signedLike own: SecRequirement) throws {
        var code: SecStaticCode?
        let strict = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, strict, own) == errSecSuccess else {
            throw Trouble("The download isn’t signed the way this copy is, so it wasn’t installed.")
        }
        // After the signature, which covers what these say. Read from the file: a bundle object may be a remembered one.
        let info = try PropertyListSerialization.propertyList(from: Data(contentsOf: new.appending(path: "Contents/Info.plist")), format: nil) as? [String: Any]
        guard info?["CFBundleIdentifier"] as? String == id,
              (info?["CFBundleShortVersionString"] as? String).flatMap({ Version($0) }) == release.version else {
            throw Trouble("The download isn’t Meniscus \(release.version).")
        }
    }

    /// The two change places in one step, so there is an app at every moment. The old one, now where the new one was, goes to the Trash;
    /// if it can't, it goes with the working folder.
    private func swap(for new: URL) throws {
        guard renamex_np(new.path, app.path, UInt32(RENAME_SWAP)) == 0 else {
            throw Trouble("The new version can’t take this one’s place: \(String(cString: strerror(errno))).")
        }
        try? FileManager.default.trashItem(at: new, resultingItemURL: nil)
    }

    /// What macOS asks of an app before it may use this one's permissions. One signed for a single build names that build alone.
    private static func ownRequirement() throws -> SecRequirement {
        var own: SecCode?, code: SecStaticCode?, requirement: SecRequirement?, information: CFDictionary?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own, SecCodeCopyStaticCode(own, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &information) == errSecSuccess,
              let certificates = (information as? [CFString: Any])?[kSecCodeInfoCertificates] as? [SecCertificate], !certificates.isEmpty,
              SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement else {
            throw Trouble("This copy was signed for one build only, so it can’t tell whether an update is real.")
        }
        return requirement
    }

    /// Opens the app once this process is gone. Call it last, and then quit.
    public func openAfterQuitting() throws {
        let helper = Process()
        helper.executableURL = URL(filePath: "/bin/sh")
        helper.arguments = ["-c", "while /bin/kill -0 \"$1\" 2> /dev/null; do /bin/sleep 0.2; done; exec /usr/bin/open \"$2\"",
                            "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        try helper.run()
    }

    // MARK: The way to GitHub

    private static func request(_ url: URL, accept: String, token: String) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue(accept, forHTTPHeaderField: "Accept")
        request.setValue("Meniscus", forHTTPHeaderField: "User-Agent")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    /// Keeps nothing: no cookies, no cache.
    private static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        // For all of it; a request's own limit only counts while nothing comes in.
        configuration.timeoutIntervalForResource = 600
        return URLSession(configuration: configuration, delegate: Redirects(), delegateQueue: nil)
    }

    /// A download is handed over to another address, which must not learn the sign-in.
    private final class Redirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            guard request.url?.scheme == "https" else { return completionHandler(nil) }
            var request = request
            if request.url?.host() != Release.host { request.setValue(nil, forHTTPHeaderField: "Authorization") }
            completionHandler(request)
        }
    }

    /// The owner's sign-in from the GitHub CLI, asked for each time. An app's `PATH` has none of the places `gh` is installed to.
    private static func signIn() async throws -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let places = ["\(home)/.local/bin/gh", "/opt/homebrew/bin/gh", "/usr/local/bin/gh"]
        guard let gh = places.first(where: FileManager.default.isExecutableFile) else {
            throw Trouble("Updates need the GitHub CLI, gh, which isn’t installed.")
        }
        let token = try await Task.detached(priority: .utility) {
            try run(gh, ["auth", "token", "--hostname", "github.com", "--user", owner], seconds: 15)
        }.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token, !token.isEmpty, !token.contains(where: \.isWhitespace) else {
            throw Trouble("The GitHub CLI isn’t signed in as \(owner). Sign in with: gh auth login")
        }
        return token
    }

    /// What a tool wrote, or nil if it failed or took too long.
    private static func run(_ tool: String, _ arguments: [String], seconds: Double) throws -> String? {
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        // A sign-in from the environment would be answered in place of the owner's own.
        process.environment = ProcessInfo.processInfo.environment.filter { !["GH_TOKEN", "GITHUB_TOKEN"].contains($0.key) }
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let late = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: late)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        late.cancel()
        return process.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }
}
