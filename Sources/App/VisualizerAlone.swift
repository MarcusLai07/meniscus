// `--visualizer [aurora|curtain|tide]`, in the packed app (scripts/app.sh): only the Visualizer, with nothing drawn on
// the menu bar. Once a second it prints how many apps play (no names), whether it listens, and how loud bass,
// middle and treble are.

import AppKit
import BarModel

@MainActor
enum VisualizerAlone {
    private static let visualizer = Visualizer()

    static func start(_ arguments: [String], defaults: UserDefaults) {
        let begin = Date()
        visualizer.theme = defaults.theme
        visualizer.look = arguments.first.flatMap(VisualizerLook.init) ?? .aurora
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            MainActor.assumeIsolated { print(String(format: "%6.1f  ", Date().timeIntervalSince(begin)) + visualizer.standing) }
        }
    }
}
