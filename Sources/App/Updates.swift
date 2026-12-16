// What is known about a newer Meniscus, for the right-click menu and Settings (docs/UPDATES.md).

import AppKit
import BarModel
import Engine

@MainActor
final class Updates: ObservableObject {
    static let shared = Updates()

    @Published private(set) var state: UpdateState
    /// Nil for a bare program, which has no version and can't be replaced.
    let version: Version?
    /// An update was asked for and failed, and the person should hear why.
    var onTrouble: () -> Void = {}

    private let updater: Updater?
    private var lastLook: Date?
    private var timer: Timer?

    private init() { (updater, version, state) = (Updater(), Updater()?.version, .unknown) }

    /// For pictures.
    init(sample: UpdateState, version: Version?) { (updater, self.version, state) = (nil, version, sample) }

    /// Half a minute after the start, and then once a day. Asked every hour whether it is time, as a timer stands still while the Mac sleeps.
    func start() {
        guard updater != nil, timer == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in self?.lookIfDue() }
        timer = .scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookIfDue() }
        }
        timer?.tolerance = 600
    }

    private func lookIfDue() {
        guard Release.isDue(last: lastLook, now: Date()) else { return }
        look(byHand: false)
    }

    func look(byHand: Bool) {
        guard let updater, !state.isBusy else { return }
        let before = state
        if byHand { state = .checking }
        Task {
            let found: Result<Release, Error>
            do { found = .success(try await updater.latest()) } catch { found = .failure(error) }
            if case .success = found { lastLook = Date() }
            // An install, or a look by hand, may have begun while this one was under way.
            guard state == (byHand ? .checking : before) else { return }
            state = before.after(found, running: updater.version, byHand: byHand, now: Date())
        }
    }

    /// Ends this process when it goes well.
    func install() {
        guard let updater, let release = state.offer else { return }
        state = .installing(release)
        Task {
            do {
                try await updater.install(release)
                try updater.openAfterQuitting()
                NSApp.terminate(nil)
            } catch {
                state = .failed(error.localizedDescription, release)
                onTrouble()
            }
        }
    }

    /// `--update`: looks once, says what it found, and quits.
    static func printLatest() {
        guard let updater = Updater() else {
            print("Only the packed app has a version to compare (scripts/app.sh).")
            return NSApp.terminate(nil)
        }
        Task {
            do {
                let release = try await updater.latest()
                print("this is \(updater.version); out is \(release.version)")
            } catch {
                print("couldn't look: \(error.localizedDescription)")
            }
            NSApp.terminate(nil)
        }
    }
}
