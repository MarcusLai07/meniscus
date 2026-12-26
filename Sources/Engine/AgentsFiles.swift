// The files of Developer and agents (docs/widgets/agents.md): its own folder with the scripts in it, and the one file of the
// person's that it changes, on their click only. Everything is written whole and moved into place.

import BarModel
import Darwin
import Foundation

public enum AgentFiles {
    public struct Trouble: LocalizedError {
        public var errorDescription: String?
        init(_ words: String) { errorDescription = words }
    }

    /// The folder, for this user alone, with the scripts as this version writes them.
    public static func prepare(_ paths: AgentPaths) throws {
        try FileManager.default.createDirectory(atPath: paths.folder, withIntermediateDirectories: true)
        var found = stat()
        guard lstat(paths.folder, &found) == 0, found.st_mode & S_IFMT == S_IFDIR, found.st_uid == getuid(), chmod(paths.folder, 0o700) == 0 else {
            throw Trouble("Meniscus’s folder for agents isn’t its own.")
        }
        for (path, text, mode) in [(paths.hook, AgentScripts.hook(paths), 0o700), (paths.statusline, AgentScripts.statusline(paths), 0o700), (paths.zsh, AgentScripts.zsh(paths), 0o600)] {
            try write(Data(text.utf8), to: path, mode: mode_t(mode))
        }
    }

    public struct Settings: Sendable {
        public var connection: AgentSettings.Connection
        public var hooksAreOff: Bool
        /// There is no `~/.claude` at all.
        public var isMissing: Bool
        /// What is wrong with the file, if something is.
        public var trouble: String?

        public init(connection: AgentSettings.Connection, hooksAreOff: Bool, isMissing: Bool, trouble: String? = nil) {
            (self.connection, self.hooksAreOff, self.isMissing, self.trouble) = (connection, hooksAreOff, isMissing, trouble)
        }
    }

    /// Reads, and changes nothing.
    public static func look(_ paths: AgentPaths) -> Settings {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: paths.claude, isDirectory: &isFolder), isFolder.boolValue else {
            return Settings(connection: .none, hooksAreOff: false, isMissing: true)
        }
        do {
            let text = try read(paths.settings).text
            var trouble: String?
            // Tried without writing, so that the page says beforehand what a click would run into.
            do { _ = try AgentSettings.connect(text, paths) } catch let problem as AgentSettings.Trouble { trouble = problem.words }
            return Settings(connection: AgentSettings.connection(text, paths), hooksAreOff: AgentSettings.hooksAreOff(text), isMissing: false, trouble: trouble)
        } catch {
            return Settings(connection: .none, hooksAreOff: false, isMissing: false, trouble: error.localizedDescription)
        }
    }

    /// Reads, and changes nothing. Nil without the file, or with nothing in it that still holds.
    public static func usage(_ paths: AgentPaths, now: Date) -> AgentUsage? {
        guard let size = (try? FileManager.default.attributesOfItem(atPath: paths.usage))?[.size] as? Int, size <= 65_536,
              let data = FileManager.default.contents(atPath: paths.usage) else { return nil }
        return AgentUsage.file(data, now: now)
    }

    public static func connect(_ paths: AgentPaths) throws {
        guard FileManager.default.fileExists(atPath: paths.claude) else { throw Trouble("Claude Code hasn’t been set up on this Mac: there is no ~/.claude.") }
        let file = try read(paths.settings)
        let change: AgentSettings.Change
        do { change = try AgentSettings.connect(file.text, paths) } catch let problem as AgentSettings.Trouble { throw Trouble(problem.words) }
        try prepare(paths)
        // As it was before anything of ours was in it.
        if let data = file.data, AgentSettings.connection(file.text, paths) == .none { try write(data, to: paths.backup, mode: 0o600) }
        // Kept before the settings point at the script that runs it.
        switch change.previous {
        case let .store(command): try write(Data(command.utf8), to: paths.previous, mode: 0o600)
        case .clear: unlink(paths.previous)
        case .keep: break
        }
        if change.text != file.text { try replace(paths.settings, with: change.text, was: file) }
    }

    public static func disconnect(_ paths: AgentPaths) throws {
        let file = try read(paths.settings)
        guard let text = file.text else { return }
        let previous = (try? String(contentsOfFile: paths.previous, encoding: .utf8))
        let next: String
        do { next = try AgentSettings.disconnect(text, paths, previous: previous) } catch let problem as AgentSettings.Trouble { throw Trouble(problem.words) }
        if next != text { try replace(paths.settings, with: next, was: file) }
    }

    // MARK: The person's file

    struct File {
        /// Where it really is, past any links.
        var path: String
        var data: Data?
        var text: String?
        var mode: mode_t
    }

    /// A link is followed to what it stands for, which is what gets written.
    static func read(_ path: String) throws -> File {
        var path = path
        var found = stat()
        for _ in 0..<16 {
            guard lstat(path, &found) == 0 else {
                if errno == ENOENT { return File(path: path, mode: 0o600) }
                throw Trouble("settings.json can’t be looked at.")
            }
            guard found.st_mode & S_IFMT == S_IFLNK else {
                guard found.st_mode & S_IFMT == S_IFREG, found.st_size <= 2 * 1_048_576 else { throw Trouble("settings.json isn’t an ordinary file of an ordinary size.") }
                guard let data = FileManager.default.contents(atPath: path), let text = String(data: data, encoding: .utf8), Data(text.utf8) == data else {
                    throw Trouble("settings.json can’t be read.")
                }
                return File(path: path, data: data, text: text, mode: found.st_mode & 0o7777)
            }
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: path)
            path = target.hasPrefix("/") ? target : (path as NSString).deletingLastPathComponent + "/" + target
        }
        throw Trouble("settings.json is a link that leads nowhere.")
    }

    private static func replace(_ path: String, with text: String, was file: File) throws {
        // Claude Code writes there too.
        try write(Data(text.utf8), to: file.path, mode: file.mode) {
            guard try read(path).data == file.data else { throw Trouble("settings.json changed just now. Try again.") }
        }
    }

    /// Whole or not at all: written beside, given its permissions, and moved over.
    static func write(_ data: Data, to path: String, mode: mode_t, before: () throws -> Void = {}) throws {
        let beside = path + ".meniscus-\(UUID().uuidString.prefix(8))"
        let descriptor = open(beside, O_WRONLY | O_CREAT | O_EXCL, mode)
        guard descriptor >= 0 else { throw Trouble("A file couldn’t be written: \(String(cString: strerror(errno))).") }
        defer { unlink(beside) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        guard fchmod(descriptor, mode) == 0 else { throw Trouble("A file’s permissions couldn’t be set.") }
        try handle.write(contentsOf: data)
        try handle.synchronize()
        try handle.close()
        try before()
        guard rename(beside, path) == 0 else { throw Trouble("A file couldn’t be moved into place: \(String(cString: strerror(errno))).") }
    }
}
