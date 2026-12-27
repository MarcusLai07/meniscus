// Starts Meniscus anew when apps refuse to be read although the person allows it (docs/ENGINE.md 4.1, BarModel's `Refusal`).

import AppKit
import BarModel
import Engine

@MainActor
final class Refusals {
    /// Asks whether nothing of the person's would be cut short now.
    var isClear: (@escaping (Bool) -> Void) -> Void = { $0(true) }

    private var refusal: Refusal
    private let defaults: UserDefaults
    /// Nil for a bare program, which nothing could open again.
    private let updater = Updater()
    private var isUnderWay = false

    /// `untrusted`: macOS says there is no permission at all.
    init(defaults: UserDefaults, untrusted: Bool = false) {
        self.defaults = defaults
        refusal = Refusal(untrusted: untrusted)
        next()
    }

    func refused(by apps: Set<pid_t>) {
        refusal.refused(by: apps)
        next()
    }

    /// When it has started anew for this.
    private var starts: [Date] {
        get { defaults.array(forKey: "refusedStarts") as? [Date] ?? [] }
        set { defaults.set(newValue, forKey: "refusedStarts") }
    }

    private func next(after longer: Double = 0) {
        guard updater != nil, !isUnderWay, let pause = refusal.pause else { return }
        isUnderWay = true
        DispatchQueue.main.asyncAfter(deadline: .now() + max(pause, longer)) { [weak self] in
            MainActor.assumeIsolated {
                self?.isUnderWay = false
                self?.ask()
            }
        }
    }

    private func ask() {
        guard refusal.pause != nil else { return }
        guard Refusal.mayRestart(starts, now: Date()) else { return next(after: 60) }
        isUnderWay = true
        SecondAsk.ask(refusal.by) { [weak self] yes in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.refusal.answered(yes) else { return self.goOn() }
                self.isClear { [weak self] clear in if clear { self?.startAnew() } else { self?.goOn() } }
            }
        }
    }

    private func goOn() {
        isUnderWay = false
        next()
    }

    private func startAnew() {
        isUnderWay = false
        // The last of them may have answered or quit meanwhile.
        guard refusal.pause != nil else { return }
        do { try updater?.openAfterQuitting() } catch { return next() }
        starts = Refusal.recent(starts, now: Date()) + [Date()]
        print("Apps refused Meniscus and wouldn't any more: starting anew")
        NSApp.terminate(nil)
    }
}
