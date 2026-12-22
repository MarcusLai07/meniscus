// The battery's panel under the pill (docs/ENGINE.md 4.3): the charge and its last hours, where the
// power comes from now, what the Mac uses, and the battery's temperature, health and cycles.

import BarModel
import Engine
import SwiftUI

struct BatteryView: View {
    static let span: TimeInterval = 6 * 3600

    var theme: Theme
    var latest: BatterySample?
    var history: [BatterySample]
    /// For pictures: shown instead of what the Mac says.
    var sample: (power: PowerReading, health: Int)?
    var openSettings: () -> Void

    @State private var live: PowerReading?
    @State private var macHealth: Int?

    private var power: PowerReading? { sample?.power ?? live }
    private var health: Int? { sample?.health ?? macHealth }

    var body: some View {
        PanelChrome(theme: theme) {
            VStack(alignment: .leading, spacing: theme.panel.gauges) {
                ChargeGauge(latest: latest, history: history, span: Self.span, power: power, status: status, remaining: remaining, theme: theme)
                UsageGauge(now: power?.system, peak: peak, history: history, span: Self.span, theme: theme)
                Readings([
                    Reading(symbol: "thermometer.medium", title: "Battery temperature", value: power?.temperature.map { Units.degrees($0) }, note: hottest(), brief: hottest(brief: true),
                            level: power?.temperature.map { min(max($0 / 50, 0), 1) }, strain: power?.temperature.map(LevelScale.battery.strain)),
                    Reading(symbol: "heart.fill", title: "Battery health", value: health.map { "\($0)%" }, note: power?.cycles.map { "\($0) cycles" },
                            level: health.map { Double($0) / 100 }, strain: health.map { LevelScale.health.strain(Double($0) / 100) }, fallsShort: true),
                ], theme: theme)
                PanelButton(title: "Battery Settings…", theme: theme, action: openSettings).padding(.top, theme.panel.gap - theme.panel.gauges + 2)
            }
        }
        .task {
            guard sample == nil else { return }
            BatteryRecorder.health { macHealth = $0 }
            // Only while the panel is open.
            while !Task.isCancelled {
                live = BatteryRecorder.power()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var full: Bool { latest.map { $0.pluggedIn && !$0.charging && $0.percent >= 100 } ?? false }

    /// macOS goes on saying so for a while when the adapter is too weak for the Mac and the battery helps out.
    private var charging: Bool { latest?.charging == true && power.map { $0.battery > -0.5 } ?? true }

    private var status: String {
        guard let latest else { return "No reading yet" }
        if charging { return "Charging" }
        return full ? "Fully charged" : latest.pluggedIn ? "Plugged in" : "On battery"
    }

    private var remaining: String? {
        guard let latest, !full else { return nil }
        guard let minutes = latest.minutesLeft else { return latest.pluggedIn && !charging ? "not charging" : nil }
        let time = String(format: "%d:%02d", minutes / 60, minutes % 60)
        if charging { return "\(time) to full" }
        return latest.pluggedIn ? "not charging" : "\(time) left"
    }

    /// The history has one value a minute, so what is shown beside the peak can be above all of them.
    private func peak(_ earlier: [Double], _ now: Double?) -> Double? {
        earlier.count > 1 ? (earlier + [now].compactMap { $0 }).max() : nil
    }

    private var peak: String? { peak(history.map(\.watts), power?.system).map { "peak \(Units.watts($0))" } }
    private func hottest(brief: Bool = false) -> String? { peak(history.compactMap(\.temperature), power?.temperature).map { "peak \(Units.degrees($0, brief: brief))" } }
}
