// Screenshots for the Tools widget, by macOS's own `screencapture` into the folder the person's screenshots go to. It needs
// Screen Recording, which `Capture` reads and asks for.

import BarModel
import Foundation
import ImageIO

public final class ToolsShots: @unchecked Sendable {
    private let lock = NSLock()
    private var running: Process?

    public init() {}

    /// Where macOS puts screenshots: what the person chose, or else the Desktop. Only read.
    public static func folder() -> URL {
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first ?? FileManager.default.homeDirectoryForCurrentUser
        guard let chosen = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !chosen.isEmpty else { return desktop }
        let url = URL(fileURLWithPath: (chosen as NSString).expandingTildeInPath, isDirectory: true)
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) && isFolder.boolValue ? url : desktop
    }

    /// Tells on the main thread whether there is a file, and whether the tool said all went well. One at a time.
    public func take(_ kind: ShotKind, to url: URL, done: @escaping @MainActor (_ written: Bool, _ fine: Bool) -> Void) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = kind.arguments(url.path)
        (process.standardOutput, process.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice)
        process.terminationHandler = { [weak self] ended in
            let written = FileManager.default.fileExists(atPath: url.path), fine = ended.terminationStatus == 0
            self?.lock.withLock { if self?.running === ended { self?.running = nil } }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(written, fine) } }
        }
        let started = lock.withLock {
            guard running == nil, (try? process.run()) != nil else { return false }
            running = process
            return true
        }
        guard started else { return DispatchQueue.main.async { MainActor.assumeIsolated { done(false, false) } } }
        // While the person is choosing, the time is theirs: two minutes for one who walked away.
        DispatchQueue.global().asyncAfter(deadline: .now() + (kind.waits ? 120 : 15)) { [weak process] in
            if let process, process.isRunning { process.terminate() }
        }
    }

    public func cancel() {
        lock.withLock {
            if let running, running.isRunning { running.terminate() }
        }
    }

    /// A small picture of a file, or nil.
    public static func thumbnail(_ url: URL, side: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: side,
                       kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
    }
}
