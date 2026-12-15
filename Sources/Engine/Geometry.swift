// Coordinates and displays. Accessibility and the window list use a top-left origin on the
// primary display; AppKit uses a bottom-left one. x is the same in both.

import AppKit
import BarModel

public enum Geometry {
    public static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.maxY ?? 0 }

    public static func appKit(_ rect: CGRect) -> NSRect {
        NSRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func appKit(_ point: CGPoint) -> NSPoint {
        NSPoint(x: point.x, y: primaryHeight - point.y)
    }

    public static func global(_ rect: NSRect) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    public static func id(of screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    /// The displays as the model sees them. A bar's height comes from the system's bar
    /// window on that display (30 pt on the external, 33 on the notched built-in), else from
    /// what was known before, else from the screen's top inset.
    public static func displays(barWindows: [CGRect], previous: [DisplayInfo]) -> [DisplayInfo] {
        NSScreen.screens.map { screen in
            let id = id(of: screen)
            let frame = global(screen.frame)
            let fromWindow = barWindows.first { abs($0.minX - frame.minX) < 1 && abs($0.width - frame.width) < 1 }?.height
            let inset = max(screen.frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
            let height = fromWindow ?? previous.first { $0.id == id }?.barHeight ?? (inset > 0 ? inset : 24)
            var notch: ClosedRange<CGFloat>?
            if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, right.minX > left.maxX {
                notch = left.maxX...right.minX
            }
            return DisplayInfo(id: id, frame: frame, barHeight: height, notch: notch)
        }
    }
}
