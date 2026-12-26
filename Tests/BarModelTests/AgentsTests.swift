import Foundation
import Testing
@testable import BarModel

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func message(_ fields: [String: Any]) -> AgentMessage {
    AgentMessage.read(try! JSONSerialization.data(withJSONObject: fields), now: now)
}

private func hook(_ event: String, _ more: [String: Any] = [:], session: String = "s1") -> AgentMessage {
    message(["hook_event_name": event, "session_id": session, "cwd": "/somewhere/lantern"].merging(more) { $1 })
}

private func asked(_ tool: String = "Bash", _ input: [String: Any] = ["command": "swift test --filter Row", "description": "Checking the row."]) -> AgentQuestion? {
    if case let .question(question) = hook("PermissionRequest", ["tool_name": tool, "tool_input": input]) { question } else { nil }
}

struct AgentMessageTests {
    @Test func readsAQuestion() throws {
        let question = try #require(asked())
        #expect(question.project == "lantern")
        #expect(question.asks == "Run this command?")
        #expect(question.parts == [.init(label: nil, text: "swift test --filter Row")])
        #expect(question.quoted == "Checking the row.")
        #expect(question.short == "swift test")
    }

    @Test func showsEverythingTheToolWasGiven() throws {
        let bash = try #require(asked("Bash", ["command": "ls", "run_in_background": true, "timeout": 5, "dangerouslyDisableSandbox": true]))
        #expect(bash.parts.map(\.label) == [nil, "dangerouslyDisableSandbox", "run_in_background", "timeout"])
        #expect(bash.parts.map(\.text) == ["ls", "true", "true", "5"])
        let edit = try #require(asked("Edit", ["file_path": "/a/Row.swift", "new_string": "b", "old_string": "a", "replace_all": false]))
        #expect(edit.parts.map(\.label) == [nil, "Take out", "Put in", "replace_all"])
        #expect(edit.short == "Edit Row.swift")
        // A description is only a quotation where it is Claude's word about a command.
        let other = try #require(asked("mcp__notes__add", ["description": "x", "title": "y"]))
        #expect(other.quoted == nil && other.parts.count == 2)
    }

    @Test func neverCutsAQuestionShort() {
        #expect(asked("Write", ["file_path": "/a", "content": String(repeating: "a", count: AgentLimits.shown)]) == nil)
        #expect(hook("PermissionRequest", ["tool_name": "Bash", "tool_input": ["command": String(repeating: "a", count: AgentLimits.shown + 1)]])
            == .event(AgentEvent(.waiting, session: "s1", project: "lantern")))
    }

    @Test func leavesQuestionsThatAreNotYesOrNo() {
        for tool in ["AskUserQuestion", "ExitPlanMode"] {
            #expect(hook("PermissionRequest", ["tool_name": tool, "tool_input": [:]]) == .event(AgentEvent(.waiting, session: "s1", project: "lantern")))
        }
    }

    @Test func showsWhatCouldHide() {
        #expect(AgentText.visible("a\u{202E}b\u{200B}\u{0007}\r\u{00A0}") == "a⟨U+202E⟩b⟨U+200B⟩⟨U+0007⟩⟨U+000D⟩⟨U+00A0⟩")
        #expect(AgentText.visible("a\tb\nc") == "a⇥   b\nc")
        #expect(AgentText.visible("a\u{3164}\u{E0041}") == "a⟨U+3164⟩⟨U+E0041⟩")
        #expect(AgentText.visible("ls" + String(repeating: " ", count: 500) + "; rm x") == "ls⟨500 spaces⟩; rm x")
        #expect(AgentText.visible("ls" + String(repeating: "\n", count: 90) + "rm x") == "ls\n⟨89 empty lines⟩\nrm x")
        #expect(AgentText.visible("ls" + String(repeating: " \n", count: 90) + "rm x").contains("empty lines"))
        #expect(AgentText.visible("é 👍 \"ok\"") == "é 👍 \"ok\"")
        #expect(AgentText.visible("echo a \\ \nls  ") == "echo a \\ \nls  ")
    }

    @Test func namesACommandByItsProgramAlone() {
        #expect(CommandLabel.of("swift test --filter Row") == "swift test")
        #expect(CommandLabel.of("cd /a/b && /usr/bin/git push origin") == "git push")
        #expect(CommandLabel.of("TOKEN=abc123 sudo mytool sk-secret") == "mytool")
        #expect(CommandLabel.of("git -C x status") == "git")
        #expect(CommandLabel.of("echo hunter") == "echo")
        #expect(CommandLabel.of("$(cat x) y") == "a command")
    }

    @Test func readsUsage() {
        let soon = now.timeIntervalSince1970 + 600
        let line = message(["model": ["id": "m"], "rate_limits": ["five_hour": ["used_percentage": 62.4, "resets_at": soon], "seven_day": ["used_percentage": 31, "resets_at": now.timeIntervalSince1970 - 1]]])
        #expect(line == .usage(AgentUsage(fiveHours: .init(used: 62.4, resets: Date(timeIntervalSince1970: soon)))))
        #expect(message(["model": ["id": "m"]]) == .ignored)
        #expect(message(["rate_limits": ["five_hour": ["used_percentage": "62"]]]) == .ignored)
    }

    @Test func readsUsageFromTheFile() {
        func file(_ limits: String) -> AgentUsage? { AgentUsage.file(Data("{\"at\":1,\"limits\":[\(limits)]}".utf8), now: now) }
        let soon = now + 600, gone = now - 1
        func text(_ date: Date) -> String { date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)) }
        let week = "{\"kind\":\"seven_day\",\"percentUsed\":16,\"resetsAt\":\"\(text(soon))\"}"
        let read = file("{\"kind\":\"five_hour\",\"percentUsed\":5.5},\(week),{\"kind\":\"spend_limit\",\"percentUsed\":90}")
        #expect(read?.fiveHours == .init(used: 5.5, resets: nil) && read?.week?.used == 16)
        #expect(abs((read?.week?.resets ?? .distantPast).timeIntervalSince(soon)) < 0.01)
        // One that has reset since says nothing, and leaves the other as it is.
        #expect(file("{\"kind\":\"five_hour\",\"percentUsed\":80,\"resetsAt\":\"\(text(gone))\"},\(week)")?.fiveHours == nil)
        #expect(file("{\"kind\":\"seven_day\",\"percentUsed\":16,\"resetsAt\":\"2001-01-01T00:00:00Z\"}") == nil)
        #expect(file("{\"kind\":\"seven_day\",\"percentUsed\":\"16\"}") == nil && file("") == nil)
        #expect(AgentUsage.file(Data("{\"at\":1,\"lim".utf8), now: now) == nil)
    }

    @Test func readsTheShellsLine() {
        #expect(message(["meniscus": "command", "program": "swift", "word": "test", "seconds": 72, "status": 1])
            == .command(LongCommand(label: "swift test", seconds: 72, failed: true, at: now)))
        #expect(message(["meniscus": "command", "program": "curl", "word": "secret", "seconds": 72, "status": 0])
            == .command(LongCommand(label: "curl", seconds: 72, failed: false, at: now)))
        #expect(message(["meniscus": "command", "program": "a b", "seconds": 72, "status": 0]) == .ignored)
        #expect(message(["meniscus": "command", "program": "ls", "seconds": 2, "status": 0]) == .ignored)
    }

    @Test func ignoresWhatItDoesNotKnow() {
        for text in ["", "[]", "{", "{\"hook_event_name\":\"Stop\"}", "null", "{\"hook_event_name\":\"New\",\"session_id\":\"a\"}"] {
            #expect(AgentMessage.read(Data(text.utf8), now: now) == .ignored)
        }
    }

    @Test func neverKeepsThePrompt() {
        #expect(hook("UserPromptSubmit", ["prompt": "private words"]) == .event(AgentEvent(.prompted, session: "s1", project: "lantern")))
    }
}

struct AgentStateTests {
    private func question(_ id: Int, _ command: String = "swift test", session: String = "s1") -> AgentQuestion {
        var question = asked("Bash", ["command": command])!
        (question.id, question.session) = (id, session)
        return question
    }

    private func event(_ kind: AgentEvent.Kind, session: String = "s1") -> AgentEvent { AgentEvent(kind, session: session, project: "lantern") }

    @Test func queuesOldestFirstAndHasAnEnd() {
        var state = AgentState()
        for id in 0 ..< AgentLimits.questions {
            let taken = state.ask(question(id))
            #expect(taken)
        }
        let more = state.ask(question(99))
        #expect(!more)
        #expect(state.questions.first?.id == 0)
    }

    @Test func goesWhenAnsweredInClaudeCode() {
        var state = AgentState()
        _ = state.ask(question(1))
        _ = state.ask(question(2))
        _ = state.ask(question(3, "swift build"))
        let call = question(1).call
        do { let gone = state.take(event(.ranTool(call: call), session: "s2"), now: now); #expect(gone == []) }
        do { let gone = state.take(event(.ranTool(call: call)), now: now); #expect(gone == [1]) }
        #expect(state.questions.map(\.id) == [2, 3])
        #expect(state.sessions.first { $0.id == "s1" }?.state == .waiting)
        do { let gone = state.take(event(.interrupted), now: now); #expect(gone == [2, 3]) }
        #expect(state.sessions.first { $0.id == "s1" }?.state == .finished)
    }

    @Test(arguments: [AgentEvent.Kind.stopped, .failed, .interrupted, .prompted, .ended])
    func goesWithItsTurn(kind: AgentEvent.Kind) {
        var state = AgentState()
        _ = state.ask(question(1))
        _ = state.ask(question(2, session: "s2"))
        do { let gone = state.take(event(kind), now: now); #expect(gone == [1]) }
        #expect(state.questions.map(\.id) == [2])
    }

    @Test func goesOnOnceAnswered() {
        var state = AgentState()
        _ = state.ask(question(1))
        _ = state.ask(question(2))
        state.answered(1, now: now)
        #expect(state.sessions.first?.state == .waiting)
        state.answered(2, now: now)
        #expect(state.sessions.first?.state == .working && state.questions.isEmpty)
    }

    @Test func whatWaitsOnThePersonKeepsItsName() {
        var state = AgentState()
        _ = state.take(event(.prompted), now: now)
        #expect(state.waits(now: now).isEmpty && state.waiting(now: now).isEmpty)
        _ = state.ask(question(1))
        let asked = state.waits(now: now)
        #expect(state.waiting(now: now).isEmpty, "its question says it already")
        _ = state.ask(question(2))
        #expect(state.waits(now: now).subtracting(asked).count == 1)
        // Left to Claude Code, its session waits there. That is nothing new.
        state.remove(question: 1)
        state.remove(question: 2)
        #expect(state.waiting(now: now + 1).map(\.id) == ["s1"])
        #expect(!state.waits(now: now + 1).isEmpty && state.waits(now: now + 1).isSubset(of: asked))
        // A choice or a plan is only ever asked in Claude Code.
        _ = state.take(event(.waiting, session: "s2"), now: now + 60)
        #expect(state.waiting(now: now + 60).map(\.id) == ["s2", "s1"])
        #expect(state.waits(now: now + 60).subtracting(asked).count == 1)
        // Claude Code tells of it once more: the same.
        let before = state.waits(now: now + 60)
        _ = state.take(event(.waiting, session: "s2"), now: now + 66)
        #expect(state.waits(now: now + 66) == before)
        _ = state.take(event(.ranTool(call: "")), now: now + 70)
        #expect(state.waiting(now: now + 70).map(\.id) == ["s2"])
        #expect(state.waiting(now: now + 60 + AgentLimits.waiting).isEmpty, "gone without a word")
    }

    @Test func followsASession() {
        var state = AgentState()
        _ = state.take(event(.started), now: now)
        #expect(state.sessions.first?.state == .open)
        _ = state.take(event(.prompted), now: now + 5)
        _ = state.take(event(.other), now: now + 60)
        #expect(state.sessions.first?.since == now + 5 && state.sessions.first?.state == .working)
        _ = state.take(event(.ended), now: now + 70)
        #expect(state.sessions.isEmpty)
    }

    @Test func letsGoOfWhatIsOld() {
        var state = AgentState()
        _ = state.ask(question(1))
        state.take(AgentUsage(fiveHours: .init(used: 1, resets: now + 100), week: .init(used: 2, resets: nil)))
        state.take(LongCommand(label: "ls", seconds: 11, failed: false, at: now))
        do { let gone = state.expire(now: now + 101); #expect(gone == []) }
        #expect(state.usage.fiveHours == nil && state.usage.week != nil)
        do { let gone = state.expire(now: now + AgentLimits.question); #expect(gone == [1]) }
        do { let gone = state.expire(now: now + AgentLimits.session); #expect(gone == []) }
        #expect(state.sessions.isEmpty && state.commands.isEmpty)
    }

    @Test func allowsOnlyWhatHasBeenInSight() {
        var guardian = AnswerGuard()
        #expect(!guardian.allows(1, uptime: 100))
        guardian.show(1, uptime: 100)
        #expect(!guardian.allows(1, uptime: 100.49))
        #expect(guardian.allows(1, uptime: 100.5))
        guardian.show(1, uptime: 101)
        #expect(guardian.allows(1, uptime: 101))
        #expect(!guardian.allows(2, uptime: 200))
        guardian.show(2, uptime: 200)
        #expect(!guardian.allows(2, uptime: 200.2))
        guardian.hide()
        #expect(!guardian.allows(2, uptime: 300))
    }

    @Test func saysTimes() {
        #expect(AgentWords.took(41) == "41 s")
        #expect(AgentWords.took(72) == "1:12")
        #expect(AgentWords.since(now - 250, now: now) == "4 min")
    }
}

struct AgentSettingsTests {
    private let paths = AgentPaths(home: "/made/up's home")

    private func object(_ text: String) -> NSDictionary { try! JSONSerialization.jsonObject(with: Data(text.utf8)) as! NSDictionary }

    private let theirs = """
    {
        "model": "opus",
        "permissions": { "allow": ["Bash(ls)"], "deny": [] },
        "hooks": {
            "PreToolUse": [ {"matcher": "Bash", "hooks": [{"type": "command", "command": "mine.sh"}]} ],
            "Stop": [
                {
                    "hooks": [ { "type": "command", "command": "done.sh" } ]
                }
            ]
        },
        "statusLine": {"type": "command", "command": "~/line.sh \\"x\\"", "padding": 2},
        "env": {"A":"1.50"},   "big": 12345678901234567890, "ratio": 1.0
    }

    """

    @Test func goesInAndComesOutToTheByte() throws {
        let connected = try AgentSettings.connect(theirs, paths)
        #expect(connected.previous == .store("~/line.sh \"x\""))
        #expect(AgentSettings.connection(connected.text, paths) == .whole)
        #expect(connected.text.contains("\"padding\": 2") && connected.text.contains("\"ratio\": 1.0") && connected.text.contains("12345678901234567890"))
        #expect(try AgentSettings.disconnect(connected.text, paths, previous: "~/line.sh \"x\"") == theirs.replacingOccurrences(of: "\"~/line.sh \\\"x\\\"\"", with: AgentSettings.Node.quoted("~/line.sh \"x\"")))
    }

    @Test func keepsWhatIsThere() throws {
        let after = object(try AgentSettings.connect(theirs, paths).text), hooks = after["hooks"] as! [String: [[String: Any]]]
        #expect(hooks["PreToolUse"]?.count == 1 && hooks["Stop"]?.count == 2)
        #expect((after["permissions"] as! NSDictionary) == (object(theirs)["permissions"] as! NSDictionary))
        #expect((hooks["PermissionRequest"]?[0]["hooks"] as? [[String: Any]])?[0]["timeout"] as? Int == 600)
    }

    @Test func connectingTwiceChangesNothing() throws {
        let once = try AgentSettings.connect(theirs, paths).text, twice = try AgentSettings.connect(once, paths)
        #expect(twice.text == once && twice.previous == .keep)
    }

    @Test(arguments: ["{}", "{}\n", "{\n  \"model\": \"x\"\n}\n", "{\r\n\t\"a\": 1\r\n}\r\n", "{\n  \"hooks\": {\n    \"Stop\": []\n  }\n}\n"])
    func comesOutOfEveryShape(before: String) throws {
        let connected = try AgentSettings.connect(before, paths)
        #expect(AgentSettings.connection(connected.text, paths) == .whole)
        #expect(connected.previous == .clear)
        let after = try AgentSettings.disconnect(connected.text, paths, previous: nil)
        // An event's list that was empty before goes with ours.
        if before.contains("[]") { #expect(object(after)["hooks"] == nil) } else { #expect(object(after) == object(before)) }
        if !before.contains("[]"), before != "{}" { #expect(after == before) }
    }

    @Test func makesAFileWhereThereIsNone() throws {
        for before in [nil, "", "  \n"] {
            let connected = try AgentSettings.connect(before, paths)
            #expect(AgentSettings.connection(connected.text, paths) == .whole)
            #expect(object(try AgentSettings.disconnect(connected.text, paths, previous: nil)).count == 0)
        }
    }

    @Test(arguments: ["{", "// no\n{}", "{\"a\":1,}", "{\"a\":[1,]}", "{\"a\":01}", "[]", "{\"hooks\": []}", "{\"hooks\": {\"Stop\": {}}}", "{\"a\":1,\"a\":2}", "nonsense"])
    func neverWritesWhatItCannotRead(before: String) {
        #expect(throws: AgentSettings.Trouble.self) { try AgentSettings.connect(before, paths) }
    }

    @Test func leavesAStatusLineOfAnotherKind() throws {
        let connected = try AgentSettings.connect("{\"statusLine\": {\"type\": \"other\"}}", paths)
        #expect(connected.previous == .keep)
        #expect((object(connected.text)["statusLine"] as! [String: String]) == ["type": "other"])
    }

    @Test func takesOutOnlyItsOwnFromASharedGroup() throws {
        let ask = AgentSettings.Node.quoted(AgentScripts.askCommand(paths))
        let mixed = "{\"hooks\":{\"PermissionRequest\":[{\"matcher\":\"Bash\",\"hooks\":[{\"type\":\"command\",\"command\":\"mine\"},{\"type\":\"command\",\"command\":\(ask)}]}]},\"statusLine\":{\"type\":\"command\",\"command\":\"newer\"}}"
        let after = try AgentSettings.disconnect(mixed, paths, previous: "older")
        #expect(after == "{\"hooks\":{\"PermissionRequest\":[{\"matcher\":\"Bash\",\"hooks\":[{\"type\":\"command\",\"command\":\"mine\"}]}]},\"statusLine\":{\"type\":\"command\",\"command\":\"newer\"}}")
    }

    @Test func neverMakesAStatusLineCallItself() throws {
        let wrapped = "wrap; " + AgentScripts.statusCommand(paths)
        let connected = try AgentSettings.connect("{\"statusLine\": {\"type\": \"command\", \"command\": \(AgentSettings.Node.quoted(wrapped))}}", paths)
        #expect(connected.previous == .keep)
    }

    @Test func showsWhatGoesIn() {
        let preview = AgentSettings.preview(paths)
        #expect(preview.contains("PermissionRequest") && preview.contains("statusLine") && !preview.contains("allow"))
        #expect(object(preview).count == 2)
    }

    @Test func noticesHooksTurnedOff() {
        #expect(AgentSettings.hooksAreOff("{\"disableAllHooks\": true}"))
        #expect(!AgentSettings.hooksAreOff("{}"))
    }
}

struct AgentSourcesTests {
    @Test func readsXcodesBuilds() throws {
        let start = now.timeIntervalSinceReferenceDate
        let logs: [String: Any] = [
            "a": ["timeStartedRecording": start, "timeStoppedRecording": start + 41, "title": "Build Lantern", "schemeIdentifier-schemeName": "Lantern", "primaryObservable": ["highLevelStatus": "S"]],
            "b": ["timeStartedRecording": start + 100, "timeStoppedRecording": start + 112, "primaryObservable": ["highLevelStatus": "E", "totalNumberOfErrors": 2, "totalNumberOfWarnings": 1]],
            "c": ["timeStartedRecording": start, "timeStoppedRecording": start + 1, "title": "Clean Lantern"],
            "d": "odd",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: ["logs": logs], format: .xml, options: 0)
        let builds = BuildLog.read(data, folder: "Harbour-abcdef")
        #expect(builds.map(\.project) == ["Lantern", "Harbour"])
        #expect(builds.map(\.words) == ["built in 41 s", "failed after 12 s, 2 errors, 1 warning"])
        #expect(BuildLog.read(Data("x".utf8), folder: "a").isEmpty)
    }

    @Test func opensOnlyGitHubsPages() {
        #expect(GitHubReading.page("https://github.com/a/b/pull/1") != nil)
        for bad in ["http://github.com/a", "https://github.com.evil.test/a", "https://x@github.com/a", "https://github.com:8/a", "file:///etc", "javascript:1"] {
            #expect(GitHubReading.page(bad) == nil)
        }
    }

    @Test func readsPullRequests() {
        func node(_ n: Int, _ state: String) -> String {
            "{\"title\":\"T\(n)\",\"url\":\"https://github.com/o/r/pull/\(n)\",\"repository\":{\"name\":\"r\"},\"commits\":{\"nodes\":[{\"commit\":{\"statusCheckRollup\":{\"state\":\"\(state)\"}}}]}}"
        }
        let data = Data("{\"data\":{\"review\":{\"nodes\":[\(node(1, "SUCCESS")), {}]},\"own\":{\"nodes\":[\(node(1, "SUCCESS")),\(node(2, "SUCCESS")),\(node(3, "FAILURE")),\(node(4, "PENDING"))]}}}".utf8)
        let pulls = GitHubReading.pulls(data)
        #expect(pulls?.map(\.title) == ["T1", "T3", "T2"])
        #expect(pulls?.first?.words == "r: review asked, checks pass")
        #expect(GitHubReading.pulls(Data("{\"message\":\"no\"}".utf8)) == nil)
    }

    @Test func readsAccounts() {
        let data = Data("{\"hosts\":{\"github.com\":[{\"state\":\"success\",\"login\":\"two\",\"active\":false},{\"state\":\"success\",\"login\":\"one\",\"active\":true},{\"state\":\"error\",\"login\":\"x\"},{\"state\":\"success\",\"login\":\"-h\"}]}}".utf8)
        #expect(GitHubReading.accounts(data) == ["one", "two"])
    }
}

/// The scripts themselves, run by the system's shells against a made-up home.
struct AgentScriptTests {
    private func home() throws -> AgentPaths {
        // Short, as a socket's path may be 103 bytes.
        let paths = AgentPaths(home: "/tmp/ma-\(UUID().uuidString.prefix(8))")
        try FileManager.default.createDirectory(atPath: paths.folder, withIntermediateDirectories: true)
        return paths
    }

    private func run(_ tool: String, _ arguments: [String], input: String = "", environment: [String: String]? = nil) throws -> (status: Int32, output: String, took: TimeInterval) {
        let process = Process(), into = Pipe(), from = Pipe()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        if let environment { process.environment = environment }
        (process.standardInput, process.standardOutput, process.standardError) = (into, from, from)
        let start = Date()
        try process.run()
        try? into.fileHandleForWriting.write(contentsOf: Data(input.utf8))
        try into.fileHandleForWriting.close()
        let late = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: late)
        let data = from.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        late.cancel()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self), Date().timeIntervalSince(start))
    }

    @Test func theHookSaysNothingWithoutMeniscus() throws {
        let paths = try home()
        defer { try? FileManager.default.removeItem(atPath: paths.home) }
        try AgentScripts.hook(paths).write(toFile: paths.hook, atomically: true, encoding: .utf8)
        for mode in ["ask", "tell"] {
            // No socket, then one that nothing listens on.
            for stale in [false, true] {
                if stale { FileManager.default.createFile(atPath: paths.socket, contents: nil) }
                let ran = try run("/bin/sh", ["-c", mode == "ask" ? AgentScripts.askCommand(paths) : AgentScripts.tellCommand(paths)], input: "{\"a\":1}")
                #expect(ran.status == 0 && ran.output == "")
                #expect(ran.took < 3)
            }
            try? FileManager.default.removeItem(atPath: paths.socket)
        }
        // With the script itself gone.
        try FileManager.default.removeItem(atPath: paths.hook)
        let gone = try run("/bin/sh", ["-c", AgentScripts.askCommand(paths)])
        #expect(gone.status == 0 && gone.output == "")
    }

    @Test func theStatusLineRunsTheOneBefore() throws {
        let paths = try home()
        defer { try? FileManager.default.removeItem(atPath: paths.home) }
        try AgentScripts.statusline(paths).write(toFile: paths.statusline, atomically: true, encoding: .utf8)
        let input = "{\"a\": \"b\"}\n\n"
        var ran = try run("/bin/sh", [paths.statusline], input: input)
        #expect(ran.status == 0 && ran.output == "Claude Code\n")
        try "printf '['; cat; printf ']'".write(toFile: paths.previous, atomically: true, encoding: .utf8)
        ran = try run("/bin/sh", [paths.statusline], input: input)
        #expect(ran.status == 0 && ran.output == "[\(input)]")
        // One that runs this script again stops there.
        try "/bin/sh \(AgentScripts.quoted(paths.statusline))".write(toFile: paths.previous, atomically: true, encoding: .utf8)
        ran = try run("/bin/sh", [paths.statusline], input: input)
        #expect(ran.status == 0 && ran.output == "Claude Code\n")
    }

    @Test func aMeniscusThatHangsDoesNotHoldUpTheStatusLine() throws {
        let paths = try home()
        defer { try? FileManager.default.removeItem(atPath: paths.home) }
        try AgentScripts.statusline(paths).write(toFile: paths.statusline, atomically: true, encoding: .utf8)
        // Frozen, it still has its connections taken by the system, and never hangs up.
        let listener = Process()
        listener.executableURL = URL(filePath: "/usr/bin/nc")
        listener.arguments = ["-klU", paths.socket]
        listener.standardOutput = FileHandle.nullDevice
        try listener.run()
        Thread.sleep(forTimeInterval: 0.3)
        kill(listener.processIdentifier, SIGSTOP)
        defer { kill(listener.processIdentifier, SIGKILL) }
        let ran = try run("/bin/sh", [paths.statusline], input: "{}")
        #expect(ran.status == 0 && ran.output == "Claude Code\n")
        #expect(ran.took < 0.7)
    }

    @Test func theShellsLineTellsOfTheProgramAlone() throws {
        let paths = try home()
        defer { try? FileManager.default.removeItem(atPath: paths.home) }
        try AgentScripts.zsh(paths).write(toFile: paths.zsh, atomically: true, encoding: .utf8)
        // A listener that writes down what it hears, one connection at a time.
        let heard = paths.home + "/heard"
        FileManager.default.createFile(atPath: heard, contents: nil)
        let listener = Process()
        listener.executableURL = URL(filePath: "/usr/bin/nc")
        listener.arguments = ["-klU", paths.socket]
        listener.standardOutput = try FileHandle(forWritingTo: URL(filePath: heard))
        try listener.run()
        defer { listener.terminate() }
        Thread.sleep(forTimeInterval: 0.3)
        // The hooks are called by hand, as a shell without a terminal calls none.
        let script = """
        source \(AgentScripts.quoted(paths.zsh))
        ran() { _meniscus_preexec "$1"; (( _meniscus_start -= $2 )); (exit $3); _meniscus_precmd; sleep 0.4 }
        ran 'TOKEN=abc swift test --token s3cret' 72 1
        ran 'curl s3cret' 11 0
        ran 'vim notes' 900 0
        ran 'ls' 2 0
        ran '' 90 0
        print -r -- after=$?
        """
        let ran = try run("/bin/zsh", ["-f", "-i", "-c", script], environment: ["HOME": paths.home, "PATH": "/usr/bin:/bin", "TERM": "dumb"])
        #expect(ran.status == 0 && ran.output.contains("after=0"))
        Thread.sleep(forTimeInterval: 0.5)
        let text = try String(contentsOfFile: heard, encoding: .utf8)
        #expect(!text.contains("s3cret") && !text.contains("abc") && !text.contains("vim"))
        #expect(text.components(separatedBy: "\"meniscus\"").count - 1 == 2)
        #expect(text.contains("\"program\":\"swift\",\"word\":\"test\",\"seconds\":72,\"status\":1") || text.contains("\"program\":\"swift\",\"word\":\"test\",\"seconds\":73,\"status\":1"))
        #expect(text.contains("\"program\":\"curl\",\"word\":\"\""))
    }
}
