// Asks apps in a second process whether they'd let us read them (docs/ENGINE.md 4.1, research/028). An app keeps its first
// answer about a process for as long as that runs, so only another one finds out that the answer has changed.

import ApplicationServices
import BarModel
import Foundation

public enum SecondAsk {
    private static let flag = "--allowed"

    /// `--allowed [PROCESS,PROCESS…]`, in the second process: 0 if macOS allows it and these apps do (`Refusal.allows`), 1 if not,
    /// and 2 if none of them said anything. Nil if this isn't one.
    public static func status(_ arguments: [String]) -> Int32? {
        guard let index = arguments.firstIndex(of: flag) else { return nil }
        let apps = arguments.dropFirst(index + 1).first?.split(separator: ",").compactMap { pid_t($0) } ?? []
        guard AXIsProcessTrusted() else { print("refused by macOS"); return 1 }
        guard !apps.isEmpty else { print("allowed by macOS"); return 0 }
        let said = apps.compactMap(Observer.isRefused), refusing = said.count { $0 }
        print("\(said.count - refusing) answer, \(refusing) refuse, \(apps.count - said.count) say nothing")
        return Refusal.allows(answering: said.count - refusing, refusing: refusing).map { $0 ? 0 : 1 } ?? 2
    }

    /// Starts one. `done` gets what it was told, on the main thread; nil if it couldn't ask.
    public static func ask(_ apps: Set<pid_t>, _ done: @escaping (Bool?) -> Void) {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = [flag, apps.sorted().map(String.init).joined(separator: ",")]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let late = DispatchWorkItem { process.terminate() }
        process.terminationHandler = { ended in
            late.cancel()
            let answer: Bool? = ended.terminationReason != .exit ? nil : [0: true, 1: false][ended.terminationStatus]
            DispatchQueue.main.async { done(answer) }
        }
        do { try process.run() } catch { return DispatchQueue.main.async { done(nil) } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: late)
    }
}
