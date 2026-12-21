// Pictures of items (docs/ENGINE.md 4.8), for the reveal bar and the settings window. The
// bar's own window is captured alone, so the items come on a clear background, without the
// wallpaper and without our covers (research 009 A), and is then cut into items. Needs Screen
// Recording; without it the reveal bar shows app icons. Every capture lights the system's
// recording dot for about a second (009 B), so pictures are taken only when something shows
// them.

import AppKit
import BarModel
import ScreenCaptureKit

public enum Capture {
    /// Whether Screen Recording is granted. Never asks.
    public static var allowed: Bool { CGPreflightScreenCaptureAccess() }

    /// Asks for Screen Recording: the system shows its prompt once, then sends the person to
    /// System Settings. Only from a click on our own "Allow" button.
    public static func requestAccess() {
        _ = CGRequestScreenCaptureAccess()
    }

    /// What is drawn of an item, trimmed at the sides to where something is, and how wide that is in points.
    public struct Glyph: Sendable {
        public let image: CGImage
        public let width: CGFloat
    }

    /// One picture of `display`'s bar, cut into the given frames (global, top-left origin);
    /// plain icons are drawn in `ink`. Calls back on the main thread, with nothing when it
    /// isn't allowed or fails.
    public static func pictures(of frames: [ItemID: CGRect], on display: DisplayInfo, ink: RGBA,
                                completion: @escaping ([ItemID: CGImage]) -> Void)
    {
        take(frames, on: display, ink: ink, trim: false) { completion($0.mapValues(\.image)) }
    }

    /// The same, each trimmed to what is drawn: the reveal bar spaces them alike.
    public static func glyphs(of frames: [ItemID: CGRect], on display: DisplayInfo, ink: RGBA,
                              completion: @escaping ([ItemID: Glyph]) -> Void)
    {
        take(frames, on: display, ink: ink, trim: true, completion: completion)
    }

    private static func take(_ frames: [ItemID: CGRect], on display: DisplayInfo, ink: RGBA, trim: Bool,
                             completion: @escaping ([ItemID: Glyph]) -> Void)
    {
        guard allowed, !frames.isEmpty else { return completion([:]) }
        Task {
            var out: [ItemID: Glyph] = [:]
            do {
                if let (image, scale) = try await barPicture(on: display), let whole = Pixels(image) {
                    let strength = Ink.strength(whole.bytes)
                    let bar = display.barRect
                    for (id, frame) in frames {
                        let local = frame.intersection(bar).offsetBy(dx: -bar.minX, dy: -bar.minY)
                        guard !local.isEmpty else { continue }
                        let rect = CGRect(x: local.minX * scale, y: local.minY * scale,
                                          width: local.width * scale, height: local.height * scale).integral
                        guard let piece = image.cropping(to: rect), var pixels = Pixels(piece) else { continue }
                        // Nothing drawn there: the app's icon says more than an empty picture.
                        guard Ink.strength(pixels.bytes) > 0.05 else { continue }
                        // As drawn on the bar, before the tint makes what is half clear on a bar without focus whole.
                        let columns = trim ? Ink.drawn(pixels.bytes, width: pixels.width) : 0 ..< pixels.width
                        Ink.tint(&pixels.bytes, ink: ink, strength: strength)
                        guard let tinted = pixels.image else { continue }
                        guard let columns, let cut = tinted.cropping(to: CGRect(x: columns.lowerBound, y: 0, width: columns.count, height: pixels.height))
                        else { continue }
                        out[id] = Glyph(image: cut, width: CGFloat(cut.width) / scale)
                    }
                }
            } catch {
                print("capture failed: \(error.localizedDescription)")
            }
            let result = out
            await MainActor.run { completion(result) }
        }
    }

    /// Pictures of other apps' windows for the dock's previews, no larger than `size` in points, each on the main thread as it
    /// comes. None for a window that opened seconds ago, which isn't listed yet (research/022 D).
    public static func windows(_ ids: [Int], within size: CGSize, each: @escaping @MainActor (Int, CGImage) -> Void) -> Task<Void, Never> {
        Task {
            guard allowed, let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false) else { return }
            await withTaskGroup(of: Void.self) { group in
                for window in content.windows where ids.contains(Int(window.windowID)) && window.frame.width > 0 && window.frame.height > 0 {
                    group.addTask {
                        // Twice the points, for a sharp picture on every display.
                        let scale = min(size.width / window.frame.width, size.height / window.frame.height, 1) * 2
                        let config = SCStreamConfiguration()
                        (config.width, config.height) = (max(Int(window.frame.width * scale), 1), max(Int(window.frame.height * scale), 1))
                        (config.showsCursor, config.ignoreShadowsSingleWindow) = (false, true)
                        let filter = SCContentFilter(desktopIndependentWindow: window)
                        guard !Task.isCancelled, let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config), !Task.isCancelled else { return }
                        await each(Int(window.windowID), image)
                    }
                }
            }
        }
    }

    /// The system's bar window on `display`, alone. Nil when that bar isn't on screen.
    private static func barPicture(on display: DisplayInfo) async throws -> (image: CGImage, scale: CGFloat)? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let bar = display.barRect
        // The Window Server's own window: no app owns it.
        guard let window = content.windows.first(where: {
            $0.windowLayer == 24 && ($0.owningApplication?.bundleIdentifier ?? "").isEmpty
                && abs($0.frame.minX - bar.minX) < 1 && abs($0.frame.minY - bar.minY) < 1
                && abs($0.frame.width - bar.width) < 1 && abs($0.frame.height - bar.height) < 1
        }) else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int(bar.width * scale)
        config.height = Int(bar.height * scale)
        config.showsCursor = false
        return (try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config), scale)
    }

    /// A picture as RGBA bytes (8 bits, premultiplied, sRGB).
    private struct Pixels {
        var bytes: [UInt8]
        let width: Int
        let height: Int

        init?(_ image: CGImage) {
            (width, height) = (image.width, image.height)
            bytes = [UInt8](repeating: 0, count: width * height * 4)
            let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let context = Self.context(buffer.baseAddress, image.width, image.height) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                return true
            }
            guard drawn else { return nil }
        }

        var image: CGImage? {
            var copy = bytes
            return copy.withUnsafeMutableBytes { Self.context($0.baseAddress, width, height)?.makeImage() }
        }

        private static func context(_ data: UnsafeMutableRawPointer?, _ width: Int, _ height: Int) -> CGContext? {
            guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
            return CGContext(data: data, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                             space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
    }
}
