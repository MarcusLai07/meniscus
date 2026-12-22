// Talks to Mail and Notes by AppleScript, for their widgets. `osascript` runs each script as a child process: it keeps the
// main thread free (`NSAppleScript` belongs to it), takes what is handed over as arguments, and can be ended when it takes too
// long. macOS counts the child's events as this app's, so the permission is the app's own, asked with the words of
// `NSAppleEventsUsageDescription`. One script runs at a time.

import AppKit
import BarModel
import CoreServices

/// One script on its way, which can be given up.
public final class ScriptJob: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var cancelled = false

    public func cancel() {
        lock.lock()
        defer { lock.unlock() }
        cancelled = true
        if process?.isRunning == true { process?.terminate() }
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func run(_ process: Process) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { return false }
        try process.run()
        self.process = process
        return true
    }
}

public enum AppScripts {
    private static let queue = DispatchQueue(label: "appscripts", qos: .utility)
    private static let asking = DispatchQueue(label: "appscripts.ask", qos: .userInitiated)

    public static func isOpen(_ app: String) -> Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: app).contains { !$0.isTerminated }
    }

    /// Never asks. Not for the main thread: it waits on macOS.
    public static func access(_ app: String) -> AppAccess { permission(app, ask: false) }

    /// Puts macOS's question, if it hasn't been answered. Only for a click on a card's button.
    public static func ask(_ app: String, then: @escaping @MainActor () -> Void) {
        asking.async {
            _ = permission(app, ask: true)
            DispatchQueue.main.async { MainActor.assumeIsolated { then() } }
        }
    }

    private static func permission(_ app: String, ask: Bool) -> AppAccess {
        guard isOpen(app) else { return .closed }
        let target = NSAppleEventDescriptor(bundleIdentifier: app)
        let status = withExtendedLifetime(target) { target.aeDesc.map { AEDeterminePermissionToAutomateTarget($0, typeWildCard, typeWildCard, ask) } }
        switch status.map(Int.init) {
        case 0: return .allowed
        case -600: return .closed
        // errAEEventWouldRequireUserConsent
        case -1744: return .ask
        default: return .denied
        }
    }

    /// Runs `script` with `arguments` if the app is open and allowed, and answers on the main thread.
    @discardableResult
    public static func run(_ script: String, in app: String, _ arguments: [String] = [], then: @escaping @MainActor (Result<String, ScriptFault>) -> Void) -> ScriptJob {
        let job = ScriptJob()
        queue.async {
            guard !job.isCancelled else { return }
            let answer: Result<String, ScriptFault>
            // Looked at right before every script: "tell application" would open a closed app, and put macOS's question
            // where nothing was clicked.
            switch access(app) {
            case .closed: answer = .failure(.closed)
            case .ask: answer = .failure(.unasked)
            case .denied: answer = .failure(.denied)
            case .allowed: answer = spawn(script, arguments, job: job, limit: 15)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { if !job.isCancelled { then(answer) } } }
        }
        return job
    }

    private static func spawn(_ script: String, _ arguments: [String], job: ScriptJob, limit: TimeInterval) -> Result<String, ScriptFault> {
        let process = Process(), input = Pipe(), output = Pipe(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = AppScripting.arguments(arguments)
        (process.standardInput, process.standardOutput, process.standardError) = (input, output, errors)
        let ended = DispatchSemaphore(value: 0), read = DispatchGroup()
        process.terminationHandler = { _ in ended.signal() }
        do {
            guard try job.run(process) else { return .failure(.failed(nil)) }
        } catch { return .failure(.failed(nil)) }
        final class Held: @unchecked Sendable { var data = Data() }
        let said = Held(), complained = Held()
        for (pipe, held) in [(output, said), (errors, complained)] {
            DispatchQueue.global(qos: .utility).async(group: read) {
                // Kept to a few megabytes, and drained to the end so the child never waits on us.
                while let chunk = try? pipe.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
                    if held.data.count < 4_000_000 { held.data.append(chunk) }
                }
            }
        }
        // A child that ended early must not end us with a broken pipe.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? input.fileHandleForWriting.write(contentsOf: Data(script.utf8))
        try? input.fileHandleForWriting.close()
        if ended.wait(timeout: .now() + limit) == .timedOut {
            process.terminate()
            if ended.wait(timeout: .now() + 1) == .timedOut { kill(process.processIdentifier, SIGKILL) }
            return .failure(.slow)
        }
        guard read.wait(timeout: .now() + 2) == .success else { return .failure(.failed(nil)) }
        guard process.terminationStatus == 0 else { return .failure(ScriptFault(stderr: String(decoding: complained.data, as: UTF8.self))) }
        return .success(String(decoding: said.data, as: UTF8.self))
    }
}
