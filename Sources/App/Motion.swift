// One motion language for everything that moves (docs/ENGINE.md 4.5).

import AppKit
import SwiftUI

enum Motion {
    /// System Settings › Accessibility › Reduce motion: things are where they go at once. What fades goes on fading.
    static var isReduced: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var spring: Animation? { isReduced ? nil : .spring(response: 0.36, dampingFraction: 0.86) }
    static var duration: Double { isReduced ? 0 : 0.32 }
    /// An app that is opening: up and down, 0.3 s each way, until it is ready. Nil under Reduce motion: it stays still.
    static var bob: Animation? { isReduced ? nil : .easeInOut(duration: 0.3).repeatForever(autoreverses: true) }
    static let curve = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
}
