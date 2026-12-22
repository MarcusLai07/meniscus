// The pull requests that wait on the person, asked for through the GitHub CLI (docs/widgets/agents.md). The CLI holds the
// sign-in: a chosen account's token goes into that one child's environment and nowhere else.

import BarModel
import Foundation

public final class GitHubCLI: @unchecked Sendable {
    public struct Trouble: LocalizedError {
        public var errorDescription: String?
        init(_ words: String) { errorDescription = words }
    }

    private let lock = NSLock()
    private var running: [Process] = []
    private var isCancelled = false
    /// A made-up home, for the check.
    private let home: String?

    public init(home: String? = nil) { self.home = home }

    /// Ends whatever runs; nothing more is started.
    public func cancel() {
        lock.withLock {
            isCancelled = true
            running.forEach { $0.terminate() }
        }
    }

    /// An app's `PATH` has none of the places `gh` is installed to.
    public static var tool: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["\(home)/.local/bin/gh", "/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: FileManager.default.isExecutableFile)
    }

    public func accounts() throws -> [String] {
        guard let output = try run(["auth", "status", "--hostname", "github.com", "--json", "hosts"]) else {
            throw Trouble("The GitHub CLI didn’t say who is signed in. It may need an update.")
        }
        return GitHubReading.accounts(output)
    }

    public func pulls(account: String?) throws -> [PullRequest] {
        var token: String?
        if let account {
            token = try run(["auth", "token", "--hostname", "github.com", "--user", account]).map { String(decoding: $0, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
            guard token?.isEmpty == false, token?.contains(where: \.isWhitespace) == false else { throw Trouble("The GitHub CLI isn’t signed in as \(account).") }
        }
        guard let output = try run(["api", "graphql", "--hostname", "github.com", "-f", "query=\(GitHubReading.query)"], token: token), let pulls = GitHubReading.pulls(output) else {
            throw Trouble("GitHub didn’t answer. Check the connection, or sign in with: gh auth login")
        }
        return pulls
    }

    /// What it wrote, or nil if it failed or took too long.
    private func run(_ arguments: [String], token: String? = nil) throws -> Data? {
        guard let tool = Self.tool else { throw Trouble("The GitHub CLI, gh, isn’t installed.") }
        let process = Process(), output = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        // A sign-in from the environment would be answered in place of gh's own, and debugging would print it.
        var environment = ProcessInfo.processInfo.environment.filter { !["GH_TOKEN", "GITHUB_TOKEN", "GH_HOST", "GH_DEBUG"].contains($0.key) }
        if let home {
            environment = environment.filter { !["GH_CONFIG_DIR", "XDG_CONFIG_HOME"].contains($0.key) }
            environment["HOME"] = home
        }
        if let token { environment["GH_TOKEN"] = token }
        environment["GH_PROMPT_DISABLED"] = "1"
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try lock.withLock {
            guard !isCancelled else { throw CancellationError() }
            try process.run()
            running.append(process)
        }
        defer { lock.withLock { running.removeAll { $0 === process } } }
        let late = DispatchWorkItem {
            process.terminate()
            // One that doesn't go when asked.
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { if process.isRunning { kill(process.processIdentifier, SIGKILL) } }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: late)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        late.cancel()
        return process.terminationStatus == 0 ? data : nil
    }
}
