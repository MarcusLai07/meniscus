// The Visualizer widget (docs/VISUALIZER.md): light on the desktop that moves to whatever the Mac plays,
// behind the desktop's icons and every window. Aurora fills the desktop; Curtain hangs from the menu bar; Tide is a
// sea at the desktop's foot.

import AppKit
import BarModel
import Engine
import MetalKit

@MainActor
final class Visualizer {
    private let ear = SoundEar()
    private var panes: [Pane] = []
    private var moment = VisualizerMoment()
    private var last = Date.distantPast
    /// How fast it moves: 1 with music, easing to a stop after it.
    private var pace = 0.0
    private var asleep = false { didSet { follow() } }

    var look = VisualizerLook.off { didSet { if look != oldValue { place() } } }

    var theme = Theme.classic {
        didSet {
            guard theme.glow != oldValue.glow else { return }
            moment.glow = theme.glow
            for pane in panes where pane.view.isPaused { pane.view.draw() }
        }
    }

    init() {
        ear.onChange = { [weak self] in self?.follow() }
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping (Visualizer) -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        on(.default, NSApplication.didChangeScreenParametersNotification) { $0.place() }
        on(workspace, NSWorkspace.accessibilityDisplayOptionsDidChangeNotification) { $0.follow() }
        on(.default, .NSProcessInfoPowerStateDidChange) { $0.follow() }
        on(workspace, NSWorkspace.screensDidSleepNotification) { $0.asleep = true }
        on(workspace, NSWorkspace.screensDidWakeNotification) { $0.asleep = false }
    }

    /// One on every display.
    private func place() {
        let painter = look == .off ? nil : VisualizerPainter.shared, screens = painter == nil ? [] : NSScreen.screens
        panes.dropFirst(screens.count).forEach { $0.close() }
        panes = Array(panes.prefix(screens.count))
        moment.look = look
        moment.glow = theme.glow
        for (index, screen) in screens.enumerated() {
            guard let painter else { break }
            if index == panes.count {
                panes.append(Pane(painter) { [weak self] pane in self?.draw(pane) } changed: { [weak self] in self?.follow() })
            }
            panes[index].place(look, on: screen)
        }
        follow()
    }

    /// Listens and moves only while there is something to see. At rest the last picture stays, which costs nothing.
    private func follow() {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, seen = panes.contains(where: \.isSeen) && !asleep
        ear.run(look != .off && seen && !still)
        let moves = ear.isListening || !moment.spectrum.isResting || pace > 0.01
        for pane in panes { pane.run(moves && !asleep) }
        if hindrance != told {
            told = hindrance
            onHindrance()
        }
    }

    private func draw(_ pane: Pane) {
        let now = Date(), passed = now.timeIntervalSince(last)
        // Two displays share one moment.
        if passed > 0.012 {
            last = now
            let seconds = min(passed, 0.1), still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            moment.spectrum.take(ear.powers(), after: seconds)
            pace += ((still ? 0 : moment.spectrum.presence) - pace) * (1 - exp(-seconds / 0.8))
            // Comes round after some hours, before the numbers get too large to move smoothly.
            moment.time = (moment.time + seconds * pace).truncatingRemainder(dividingBy: 20000)
        }
        var moment = moment
        moment.middle = pane.middle
        VisualizerPainter.shared?.draw(moment, in: pane.view)
        if !ear.isListening, moment.spectrum.isResting, pace <= 0.01 { follow() }
    }

    /// It stands still for another reason, or for none any more.
    var onHindrance: () -> Void = {}
    private var told: Hindrance?

    /// Why the light stands still although it is on; nothing when it only waits for something to play.
    var hindrance: Hindrance? {
        if look == .off { return nil }
        if Motion.isReduced { return .reducedMotion }
        if !SoundEar.isPossible { return .notPacked }
        return ear.hearsNothing ? .silence : nil
    }

    enum Hindrance {
        case reducedMotion, notPacked, silence

        var text: String {
            switch self {
            case .reducedMotion: "It stands still while Reduce motion is on in System Settings › Accessibility."
            case .notPacked: "It hears nothing when started from a terminal. scripts/app.sh makes the app that can."
            case .silence: "Only silence came through so far. If something does play, macOS may not allow Meniscus to hear it."
            }
        }
    }

    /// For checks.
    var standing: String {
        "\(ear.standing), \(panes.count { $0.isSeen }) of \(panes.count) seen, \(panes.count { !$0.view.isPaused }) moving, bass/middle/treble "
            + moment.spectrum.thirds.map { String(format: "%.2f", $0) }.joined(separator: " ")
    }
}

/// The light on one display.
@MainActor
private final class Pane: NSObject, MTKViewDelegate {
    let view: MTKView
    private let window: Tile
    private let paint: (Pane) -> Void
    private var watcher: NSObjectProtocol?
    /// Where the notch is, as a part of the width.
    private(set) var middle = 0.5

    var isSeen: Bool { window.isVisible && window.occlusionState.contains(.visible) }

    init(_ painter: VisualizerPainter, paint: @escaping (Pane) -> Void, changed: @escaping () -> Void) {
        self.paint = paint
        view = MTKView(frame: .zero, device: painter.device)
        // On the wallpaper, below the desktop's icons.
        window = Tile(level: Int(CGWindowLevelForKey(.desktopWindow)) + 1, clickThrough: true)
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        super.init()
        view.colorPixelFormat = VisualizerPainter.pixels
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        view.layer?.isOpaque = false
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.autoResizeDrawable = false
        view.isPaused = true
        view.delegate = self
        window.contentView = view
        watcher = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated(changed)
        }
    }

    func place(_ look: VisualizerLook, on screen: NSScreen) {
        var frame = Geometry.global(screen.frame)
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            middle = ((left.maxX + right.minX) / 2 - screen.frame.minX) / screen.frame.width
        } else {
            middle = 0.5
        }
        let height = (frame.height * look.reach).rounded()
        switch look {
        case .off, .aurora: break
        case .curtain:
            let bar = max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
            frame = CGRect(x: frame.minX, y: frame.minY + bar, width: frame.width, height: height)
        case .tide:
            frame = CGRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height)
        }
        window.move(to: frame, animated: false)
        // It is soft, so a pixel a point is enough, and for the Aurora half of that.
        let sharp = look == .aurora ? 0.5 : 1
        view.drawableSize = CGSize(width: (frame.width * sharp).rounded(), height: (frame.height * sharp).rounded())
        window.show()
        // Also when nothing moves.
        view.draw()
    }

    func run(_ on: Bool) {
        view.preferredFramesPerSecond = ProcessInfo.processInfo.isLowPowerModeEnabled ? 20 : 30
        let paused = !on || !isSeen
        if view.isPaused != paused { view.isPaused = paused }
    }

    func close() {
        if let watcher { NotificationCenter.default.removeObserver(watcher) }
        view.isPaused = true
        view.delegate = nil
        window.hide()
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) { paint(self) }
}
