// Pictures of items for the reveal bar (docs/ENGINE.md stage 2d, pulled forward from
// stage 3). One capture of a whole bar without our own windows, cut into items: it costs
// about 30 ms, the same as one item (research 005 E), and shows the real items under our
// covers (003 P). Needs Screen Recording; without it the reveal bar shows app icons.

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

    /// One picture of `display`'s bar, cut into the given frames (global, top-left origin)
    /// without the bar behind them; plain icons are drawn in `ink`. Calls back on the main
    /// thread, with nothing when it isn't allowed or fails.
    public static func pictures(of frames: [ItemID: CGRect], on display: DisplayInfo, ink: RGBA,
                                completion: @escaping ([ItemID: CGImage]) -> Void)
    {
        guard allowed, !frames.isEmpty else { return completion([:]) }
        let own = ProcessInfo.processInfo.processIdentifier
        Task {
            var out: [ItemID: CGImage] = [:]
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                if let screen = content.displays.first(where: { $0.displayID == display.id }) {
                    let ours = content.windows.filter { $0.owningApplication?.processID == own }
                    let filter = SCContentFilter(display: screen, excludingWindows: ours)
                    let scale = CGFloat(filter.pointPixelScale)
                    let bar = display.barRect
                    let config = SCStreamConfiguration()
                    // In the display's own points.
                    config.sourceRect = CGRect(x: 0, y: 0, width: bar.width, height: bar.height)
                    config.width = Int(bar.width * scale)
                    config.height = Int(bar.height * scale)
                    config.showsCursor = false
                    let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
                    for (id, frame) in frames {
                        let local = frame.intersection(bar).offsetBy(dx: -bar.minX, dy: -bar.minY)
                        guard !local.isEmpty else { continue }
                        let pixels = CGRect(x: local.minX * scale, y: local.minY * scale,
                                            width: local.width * scale, height: local.height * scale).integral
                        if let piece = image.cropping(to: pixels) { out[id] = cutOut(piece, ink: ink) ?? piece }
                    }
                }
            } catch {
                print("capture failed: \(error.localizedDescription)")
            }
            let result = out
            await MainActor.run { completion(result) }
        }
    }

    private static func cutOut(_ image: CGImage, ink: RGBA) -> CGImage? {
        let (width, height) = (image.width, image.height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        return pixels.withUnsafeMutableBytes { buffer -> CGImage? in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            var copy = [UInt8](buffer)
            Cutout.cut(&copy, width: width, height: height, ink: ink)
            buffer.copyBytes(from: copy)
            return context.makeImage()
        }
    }
}
