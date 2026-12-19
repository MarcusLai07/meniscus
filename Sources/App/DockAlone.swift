// `--dock [edge] [hide]`: only the dock (docs/DOCK.md), at the foot of every display, to try beside any other dock. It starts
// from the macOS Dock's apps and the running ones, and keeps what changes in memory: it saves no list. With `edge` it hides
// until the pointer reaches the bottom edge. With `hide` the macOS Dock is hidden while it runs, and put back as it was when it
// stops, or left as it is if something else hid it; a run that was killed leaves it hidden until the next `--dock`. Without
// `hide` it only reads the macOS Dock's settings. It prints counts, never names. What it does is `DockController`'s.

import AppKit
import BarModel

@MainActor
enum DockAlone {
    private static var dock: DockController?

    static func start(_ arguments: [String], defaults: UserDefaults) {
        let dock = DockController(defaults: defaults, keepsList: false, talks: true)
        dock.hides = arguments.contains("edge")
        dock.start(takingRealDock: arguments.contains("hide"))
        self.dock = dock
        print("Dock alone\(dock.hides ? ", hidden until the edge" : "")\(dock.hotkeyTaken ? "; ⌃⌥⌘D is taken by another app" : ", ⌃⌥⌘D hides and shows it"). Press Ctrl-C to quit.")
    }

    /// When it quits: the macOS Dock as it was, if this run hid it.
    static func stop() {
        dock?.stop()
        dock = nil
    }
}
