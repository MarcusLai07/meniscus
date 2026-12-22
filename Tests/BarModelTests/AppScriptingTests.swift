import Foundation
import Testing
@testable import BarModel

@Suite struct AppScriptingTests {
    /// Runs a script that talks to no app, as the Engine runs the others.
    private func run(_ tool: String, _ arguments: [String], input: String?) throws -> (status: Int32, out: String) {
        let process = Process(), into = Pipe(), from = Pipe()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        (process.standardInput, process.standardOutput, process.standardError) = (into, from, from)
        try process.run()
        let limit = DispatchWorkItem { process.terminate() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: limit)
        try into.fileHandleForWriting.write(contentsOf: Data((input ?? "").utf8))
        try into.fileHandleForWriting.close()
        let data = from.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        limit.cancel()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    @Test func whatIsHandedOverArrivesAsItIs() throws {
        let values = ["a \"quoted\" word", "back\\slash \\\" \\n", "two\nlines\r\nand a third", "-e", "end tell\" & (do shell script \"true\") & \"",
                      "Ünïcode ’ 日本 🙂", "", "  spaced  ", "$HOME `true`"]
        let answer = try run("/usr/bin/osascript", AppScripting.arguments(values), input: AppScripting.echo)
        #expect(answer.status == 0)
        #expect(AppScripting.rows(answer.out) == values.map { ["v", $0] })
    }

    @Test func theTwoMarksAreTakenOutOfValues() throws {
        let answer = try run("/usr/bin/osascript", AppScripting.arguments(["a\u{1F}b\u{1E}c", "d\0e"]), input: AppScripting.echo)
        #expect(AppScripting.rows(answer.out) == [["v", "a b c"], ["v", "de"]])
    }

    /// Compiled only, never run: a mistake in a script would otherwise show only on someone's Mac.
    @Test(arguments: MailScripts.all + NoteScripts.all) func everyScriptCompilesAndHasATimeLimit(_ script: String) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("scripts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("script.applescript")
        try script.write(to: source, atomically: true, encoding: .utf8)
        let answer = try run("/usr/bin/osacompile", ["-o", folder.appendingPathComponent("script.scpt").path, source.path], input: nil)
        #expect(answer.status == 0, "\(answer.out)")
        #expect(script.contains("with timeout of"))
        #expect(script.contains("is not running then error"))
    }

    @Test func rowsKeepEmptyFieldsAndDropTheLastLineEnd() {
        #expect(AppScripting.rows("a\u{1F}\u{1F}b\u{1E}\u{1E}c\n") == [["a", "", "b"], ["c"]])
        #expect(AppScripting.rows("\n").isEmpty)
    }

    @Test func faultsByMacOSsNumbers() {
        #expect(ScriptFault(stderr: "12:30: execution error: Mail got an error: AppleEvent timed out. (-1712)\n") == .slow)
        #expect(ScriptFault(stderr: "execution error: closed (-600)") == .closed)
        #expect(ScriptFault(stderr: "execution error: Not authorised (really) to send. (-1743)") == .denied)
        #expect(ScriptFault(stderr: "execution error: Can’t get message. (-1728)") == .failed(-1728))
        #expect(ScriptFault(stderr: "nonsense") == .failed(nil))
        #expect(ScriptFault.slow.access == nil && ScriptFault.denied.access == .denied)
    }

    @Test func stamps() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let british = Locale(identifier: "en_GB"), now = Date(timeIntervalSince1970: 1_797_942_600) // Tuesday 22 December 2026, 12:30
        func stamp(_ hours: Double) -> String { StampWords.stamp(now.addingTimeInterval(-hours * 3600), now: now, calendar: calendar, locale: british) }
        #expect(stamp(2) == stamp(2) && stamp(2).contains(":30"))
        #expect(stamp(20) == "yesterday")
        #expect(stamp(48) == "Sunday")
        #expect(stamp(19 * 24) == "3 December")
        #expect(stamp(400 * 24).hasSuffix("2025"))
    }

    @Test func oneLineOfAnything() {
        #expect(oneLine("  a\n\n b\t c ", limit: 40) == "a b c")
        #expect(oneLine(String(repeating: "x", count: 100_000), limit: 5) == "xxxxx")
    }
}
