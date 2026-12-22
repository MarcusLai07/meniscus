// The socket Claude Code's hooks, its status line and the shell's line talk to (docs/widgets/agents.md). Only this user's
// processes are heard, one message a connection, and everything said is treated as hostile. A question's connection stays
// open until it is answered or the script goes away; closing it without a word leaves the question to Claude Code.

import BarModel
import Darwin
import Foundation

public final class AgentBridge: @unchecked Sendable {
    public struct Trouble: LocalizedError {
        public var errorDescription: String?
    }

    private final class Connection {
        let descriptor: Int32
        var source: DispatchSourceRead?
        var data = Data()
        /// Asked, and waiting for the person.
        var isWaiting = false

        init(_ descriptor: Int32) { self.descriptor = descriptor }
    }

    private let path: String
    private let queue = DispatchQueue(label: "agents.bridge", qos: .userInitiated)
    private let hear: @MainActor (AgentMessage) -> Void
    private let gone: @MainActor (Int) -> Void
    private var listener: DispatchSourceRead?
    private var connections: [Int: Connection] = [:]
    private var timer: DispatchSourceTimer?
    private var number = 0

    /// `gone`: a question's script went away unanswered.
    public init(path: String, hear: @escaping @MainActor (AgentMessage) -> Void, gone: @escaping @MainActor (Int) -> Void) {
        (self.path, self.hear, self.gone) = (path, hear, gone)
    }

    public func start() throws {
        try queue.sync {
            guard listener == nil else { return }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            let bytes = Array(path.utf8)
            guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Trouble(errorDescription: "The home folder’s name is too long for a socket.") }
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
            func with(_ call: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
                withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { call($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
            }
            // One that answers is another copy's, and stays its.
            let probe = socket(AF_UNIX, SOCK_STREAM, 0)
            let taken = with { connect(probe, $0, $1) } == 0
            close(probe)
            guard !taken else { throw Trouble(errorDescription: "Another copy of Meniscus is listening already.") }
            unlink(path)
            let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
            guard descriptor >= 0, with({ bind(descriptor, $0, $1) }) == 0, chmod(path, 0o600) == 0, listen(descriptor, 32) == 0,
                  fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else {
                if descriptor >= 0 { close(descriptor) }
                throw Trouble(errorDescription: "The socket for Claude Code couldn’t be opened.")
            }
            let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
            source.setEventHandler { [weak self] in self?.take(descriptor) }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            listener = source
        }
    }

    public func stop() {
        queue.sync {
            guard listener != nil else { return }
            listener?.cancel()
            listener = nil
            unlink(path)
            Array(connections.keys).forEach(end)
            watch()
        }
    }

    public func answer(_ id: Int, allow: Bool) {
        queue.async { [self] in
            guard let connection = connections[id], connection.isWaiting else { return }
            say(allow ? AgentScripts.allow : AgentScripts.deny, to: connection.descriptor)
            end(id)
            watch()
        }
    }

    /// Without an answer: Claude Code goes on asking by itself.
    public func drop(_ id: Int) {
        queue.async { [self] in
            end(id)
            watch()
        }
    }

    // MARK: On the queue

    private func say(_ words: String, to descriptor: Int32) {
        _ = words.utf8CString.withUnsafeBytes { send(descriptor, $0.baseAddress, $0.count - 1, 0) }
    }

    private func take(_ listening: Int32) {
        let descriptor = accept(listening, nil, nil)
        guard descriptor >= 0 else { return }
        var user = uid_t(), group = gid_t(), on: Int32 = 1
        guard getpeereid(descriptor, &user, &group) == 0, user == getuid(), connections.count < 48,
              setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size)) == 0, fcntl(descriptor, F_SETFL, O_NONBLOCK) == 0 else {
            close(descriptor)
            return
        }
        number += 1
        let id = number, connection = Connection(descriptor)
        let source = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        source.setEventHandler { [weak self] in self?.read(id) }
        // Closed only once the source has let go of it.
        source.setCancelHandler { close(descriptor) }
        connection.source = source
        connections[id] = connection
        source.resume()
        // One that never finishes what it says.
        queue.asyncAfter(deadline: .now() + 5) { [weak self] in
            if self?.connections[id]?.source != nil, self?.connections[id]?.isWaiting == false { self?.end(id) }
        }
    }

    /// The script's end of the line shuts as soon as it has said everything.
    private func read(_ id: Int) {
        guard let connection = connections[id], !connection.isWaiting else { return }
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = Darwin.read(connection.descriptor, &buffer, buffer.count)
            if count > 0 {
                connection.data.append(contentsOf: buffer[0..<count])
                if connection.data.count > AgentLimits.message { return end(id) }
            } else if count == 0 {
                return heard(id, connection)
            } else {
                if errno != EAGAIN && errno != EINTR { end(id) }
                return
            }
        }
    }

    private func heard(_ id: Int, _ connection: Connection) {
        let message = AgentMessage.read(connection.data, now: Date())
        connection.data = Data()
        switch message {
        case .ping:
            say(AgentScripts.pong, to: connection.descriptor)
            end(id)
        case var .question(question):
            // Reading is over, and the descriptor stays: its source would fire for ever at the end of what was said.
            connection.isWaiting = true
            connection.source?.suspend()
            question.id = id
            watch()
            tell(.question(question))
        case .ignored: end(id)
        default:
            end(id)
            tell(message)
        }
    }

    private func tell(_ message: AgentMessage) {
        DispatchQueue.main.async { [hear] in MainActor.assumeIsolated { hear(message) } }
    }

    private func end(_ id: Int) {
        guard let connection = connections.removeValue(forKey: id) else { return }
        // A suspended source has to run again to be cancelled.
        if connection.isWaiting { connection.source?.resume() }
        connection.source?.cancel()
        connection.source = nil
    }

    /// Once a second while something is asked: whether its script is still there.
    private func watch() {
        let any = connections.values.contains(where: \.isWaiting)
        if !any {
            timer?.cancel()
            timer = nil
        } else if timer == nil {
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 1, repeating: 1, leeway: .milliseconds(100))
            timer.setEventHandler { [weak self] in self?.look() }
            timer.resume()
            self.timer = timer
        }
    }

    private func look() {
        for (id, connection) in connections where connection.isWaiting {
            var nothing: UInt8 = 0
            // Sends nothing at all, and fails once the other end is closed.
            guard send(connection.descriptor, &nothing, 0, 0) < 0 else { continue }
            end(id)
            DispatchQueue.main.async { [gone] in MainActor.assumeIsolated { gone(id) } }
        }
        watch()
    }
}
