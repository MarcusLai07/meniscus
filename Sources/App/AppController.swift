// Wires the engine to the surface.

import AppKit
import BarModel
import Engine

final class AppController: NSObject, NSApplicationDelegate {
    private let defaults = UserDefaults(suiteName: "com.marcuslai.menubar-fluid") ?? .standard
    private let observer = Observer()
    private let windows = WindowWatch()
    private lazy var actuator = Actuator(observer: observer)
    private let battery = BatteryRecorder(directory: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("menubar-fluid"))
    private var surface: Surface!
    private var displays: [DisplayInfo] = []
    private var themeTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard AXIsProcessTrusted() else {
            print("""
            menubar-fluid needs Accessibility to read the menu bar. Allow the app you run it from \
            under System Settings › Privacy & Security › Accessibility, then start it again.
            """)
            NSApp.terminate(nil)
            return
        }
        actuator.dryRun = ProcessInfo.processInfo.environment["FLUID_DRY_RUN"] == "1"
        if CommandLine.arguments.contains("--plan") { return printPlan() }

        surface = Surface(theme: Theme.named(defaults.string(forKey: "theme")))
        surface.onAction = { [weak self] action, snapshot in self?.handle(action, on: snapshot) }
        observer.onChange = { [weak self] snapshots in self?.surface.update(snapshots: snapshots) }
        windows.onChange = { [weak self] state in self?.windowsChanged(state) }
        battery.onChange = { [weak self] in
            guard let self else { return }
            self.surface.update(battery: self.battery.latest, history: self.battery.history.samples)
        }

        displays = Geometry.displays(barWindows: WindowWatch.read().bars, previous: [])
        windows.update(displays: displays.map(\.frame))
        windows.start()
        observer.start(displays: displays)
        battery.start()

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.reloadDisplays() }
        // The theme can also be set from outside: defaults write com.marcuslai.menubar-fluid theme nord
        themeTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.surface.theme = Theme.named(self.defaults.string(forKey: "theme"))
        }
        print("menubar-fluid running: theme \(surface.theme.name), \(displays.count) display(s), battery \(battery.available ? "yes" : "no")")
    }

    /// `--plan`: read the bar once, print what would be drawn where, and quit. Draws nothing.
    private func printPlan() {
        let state = WindowWatch.read()
        displays = Geometry.displays(barWindows: state.bars, previous: [])
        let theme = Theme.named(defaults.string(forKey: "theme"))
        func short(_ r: CGRect) -> String { "x \(Int(r.minX))–\(Int(r.maxX)) y \(Int(r.minY)) h \(Int(r.height))" }
        print("theme \(theme.name); bar windows \(state.bars.map(short)); Mission Control \(state.missionControl)")
        if let sample = BatteryRecorder.read() { print("battery \(sample.percent)% \(String(format: "%.1f", sample.watts)) W charging \(sample.charging)") }
        observer.onChange = { snapshots in
            for snapshot in snapshots {
                let d = snapshot.display
                print("\ndisplay \(d.id) \(short(d.frame)) bar \(d.barHeight) notch \(d.notch.map { "\($0)" } ?? "none") focused \(snapshot.focused)")
                print("  menus \(snapshot.menus.map { "\(Int($0.lowerBound))–\(Int($0.upperBound))" } ?? "none")")
                for item in snapshot.items {
                    print("  item \(short(item.frame)) \(item.source) \(item.kind) \(item.id)")
                }
                let run = Plan.statusRun(snapshot)
                let pill = run.map { Plan.pillFrame(snapshot, run: $0, theme: theme) }
                print("  pill \(pill.map(short) ?? "none") over \(run?.items.map { "\($0.kind)" } ?? [])")
                for shape in Plan.backdrop(snapshot, theme: theme, pill: pill) {
                    print("  shape \(shape.id) \(short(shape.rect))")
                }
            }
            NSApp.terminate(nil)
        }
        observer.start(displays: displays)
    }

    func applicationWillTerminate(_ notification: Notification) {
        battery.stop()
        observer.stop()
        windows.stop()
    }

    private func windowsChanged(_ state: WindowState) {
        surface.update(windows: state)
        // A bar's height is known for sure only from its window; pick it up when it shows.
        let next = Geometry.displays(barWindows: state.bars, previous: displays)
        if next != displays { reloadDisplays(next) }
    }

    private func reloadDisplays(_ next: [DisplayInfo]? = nil) {
        displays = next ?? Geometry.displays(barWindows: windows.state.bars, previous: displays)
        windows.update(displays: displays.map(\.frame))
        observer.update(displays: displays)
    }

    private func handle(_ action: PillAction, on snapshot: BarSnapshot) {
        switch action {
        case .battery:
            surface.toggle(.battery, on: snapshot)
        case .clock:
            surface.toggle(.calendar, on: snapshot)
        case .controlCenter:
            open(.controlCenter, on: snapshot)
        case .notificationCenter:
            // A press on the Clock doesn't open Notification Center; a real click does (003 C).
            if let clock = snapshot.item(.clock) {
                actuator.click(at: CGPoint(x: clock.frame.midX, y: clock.frame.midY), through: surface.allWindows)
            }
        case let .theme(id):
            defaults.set(id, forKey: "theme")
            surface.theme = Theme.named(id)
        case .quit:
            NSApp.terminate(nil)
        }
    }

    /// Press the real item where Accessibility describes it; on a display without focus,
    /// click where it is drawn instead, which also moves focus there.
    private func open(_ kind: Kind, on snapshot: BarSnapshot) {
        guard let item = snapshot.item(kind) else { return }
        if snapshot.focused, item.source == .read {
            actuator.press(item.id)
        } else {
            actuator.click(at: CGPoint(x: item.frame.midX, y: item.frame.midY), through: surface.allWindows)
        }
    }
}
