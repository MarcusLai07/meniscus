// `--check agents`: the real socket and the real scripts, in a home made up in a temporary folder.

import BarModel
import Engine
import Foundation

@MainActor
enum AgentsCheck {
    private final class Heard {
        var questions: [Int] = [], gone = 0, events = 0, usage = 0, commands = 0
    }

    static func run() async -> [String] {
        // Short, as a socket's path may be 103 bytes.
        let paths = AgentPaths(home: "/tmp/meniscus-check-\(UUID().uuidString.prefix(8))")
        defer { try? FileManager.default.removeItem(atPath: paths.home) }
        let heard = Heard()
        let bridge = AgentBridge(path: paths.socket, hear: { message in
            switch message {
            case let .question(question): heard.questions.append(question.id)
            case .event: heard.events += 1
            case .usage: heard.usage += 1
            case .command: heard.commands += 1
            case .ping, .ignored: break
            }
        }, gone: { _ in heard.gone += 1 })
        do {
            try FileManager.default.createDirectory(atPath: paths.claude, withIntermediateDirectories: true)
            try AgentFiles.prepare(paths)
        } catch {
            return ["the made-up home couldn’t be written"]
        }
        var lines: [String] = []

        // Nobody listening.
        let silent = await script(paths, AgentScripts.askCommand(paths), asked)
        lines.append("nobody listening: \(silent.output.isEmpty && silent.status == 0 ? "silent" : "NOT silent") after \(Int(silent.took * 1000)) ms")

        do { try bridge.start() } catch { return lines + ["socket: doesn’t open"] }
        defer { bridge.stop() }
        lines.append("socket: opens")

        for (allow, words) in [(false, "deny"), (true, "allow")] {
            let before = heard.questions.count
            let running = Task { await script(paths, AgentScripts.askCommand(paths), asked) }
            if await wait({ heard.questions.count > before }), let id = heard.questions.last { bridge.answer(id, allow: allow) }
            let ran = await running.value
            let expected = (allow ? AgentScripts.allow : AgentScripts.deny) + "\n"
            lines.append("made-up question, answered \(words): \(ran.output == expected && ran.status == 0 ? "comes back" : "DOESN’T come back")")
        }
        do {
            let before = heard.questions.count
            let running = Task { await script(paths, AgentScripts.askCommand(paths), asked) }
            if await wait({ heard.questions.count > before }), let id = heard.questions.last { bridge.drop(id) }
            let ran = await running.value
            lines.append("left to Claude Code: \(ran.output.isEmpty && ran.status == 0 ? "silent" : "NOT silent")")
        }
        do {
            let before = heard.questions.count
            // The script is ended while its question waits, as when Claude Code gives up on it.
            let running = Task { await script(paths, AgentScripts.askCommand(paths), asked, seconds: 1.5) }
            _ = await wait { heard.questions.count > before }
            _ = await running.value
            let noticed = await wait { heard.gone == 1 }
            lines.append("script gone while asking: \(noticed ? "noticed" : "NOT noticed")")
        }
        _ = await script(paths, AgentScripts.tellCommand(paths), #"{"hook_event_name":"Stop","session_id":"check","cwd":"/made/up"}"#)
        let status = await script(paths, AgentScripts.statusCommand(paths), #"{"rate_limits":{"five_hour":{"used_percentage":1}}}"#)
        _ = await wait { heard.events == 1 && heard.usage == 1 }
        lines.append("events heard: \(heard.events), readings of usage: \(heard.usage), status line says \(status.output.split(separator: "\n").count) line")

        // In and out of a made-up settings file that is a link.
        do {
            let real = paths.home + "/real.json", text = "{\n  \"model\": \"x\",\n  \"statusLine\": {\"type\": \"command\", \"command\": \"echo mine\"}\n}\n"
            try Data(text.utf8).write(to: URL(filePath: real))
            try FileManager.default.setAttributes([.posixPermissions: 0o640], ofItemAtPath: real)
            try FileManager.default.createSymbolicLink(atPath: paths.settings, withDestinationPath: "../real.json")
            try AgentFiles.connect(paths)
            let once = try String(contentsOfFile: real, encoding: .utf8)
            try AgentFiles.connect(paths)
            let twice = try String(contentsOfFile: real, encoding: .utf8)
            let kept = await script(paths, AgentScripts.statusCommand(paths), "{}")
            let whole = AgentFiles.look(paths).connection == .whole
            try AgentFiles.disconnect(paths)
            let after = try String(contentsOfFile: real, encoding: .utf8)
            let mode = (try FileManager.default.attributesOfItem(atPath: real)[.posixPermissions] as? Int) ?? 0
            let linked = (try? FileManager.default.destinationOfSymbolicLink(atPath: paths.settings)) == "../real.json"
            let good = [whole, once == twice, kept.output == "mine\n", after == text, mode == 0o640, linked]
            lines.append("connect and disconnect through a link: \(good.filter { $0 }.count) of \(good.count) as they should be")
        } catch {
            lines.append("connect and disconnect: failed")
        }
        return lines
    }

    private static let asked = #"{"hook_event_name":"PermissionRequest","session_id":"check","cwd":"/made/up","tool_name":"Bash","tool_input":{"command":"echo hello"}}"#

    private static func wait(_ until: () -> Bool) async -> Bool {
        for _ in 0..<300 {
            if until() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// As Claude Code runs it: through the shell, with the message on its way in.
    private static func script(_ paths: AgentPaths, _ command: String, _ input: String, seconds: Double = 10) async -> (status: Int32, output: String, took: Double) {
        await Task.detached {
            let process = Process(), into = Pipe(), from = Pipe()
            process.executableURL = URL(filePath: "/bin/sh")
            process.arguments = ["-c", command]
            (process.standardInput, process.standardOutput, process.standardError) = (into, from, FileHandle.nullDevice)
            let start = Date()
            guard (try? process.run()) != nil else { return (Int32(-1), "", 0.0) }
            try? into.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try? into.fileHandleForWriting.close()
            // The whole group, so that `nc` goes with it.
            let late = DispatchWorkItem {
                let children = Process()
                children.executableURL = URL(filePath: "/usr/bin/pkill")
                children.arguments = ["-P", String(process.processIdentifier)]
                try? children.run()
                children.waitUntilExit()
                process.terminate()
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: late)
            let data = from.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            late.cancel()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self), Date().timeIntervalSince(start))
        }.value
    }
}
