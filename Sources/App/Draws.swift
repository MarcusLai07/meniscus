// How often what is on the bar is drawn. With MENISCUS_DRAWS=1 the counts are printed once a minute: a bar at rest should
// hardly draw at all, whatever its look (docs/THEMES.md).

import Foundation

@MainActor
enum Draws {
    private static let on = ProcessInfo.processInfo.environment["MENISCUS_DRAWS"] == "1"
    private static var counts: [String: Int] = [:]
    private static var printing: Timer?

    static func count(_ part: String) {
        guard on else { return }
        counts[part, default: 0] += 1
        if printing == nil { printing = .scheduledTimer(withTimeInterval: 60, repeats: true) { _ in MainActor.assumeIsolated { report() } } }
    }

    private static func report() {
        let all = counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        print("draws in a minute: \(counts.values.reduce(0, +)) (\(all))")
        fflush(stdout)
        counts = [:]
    }
}
