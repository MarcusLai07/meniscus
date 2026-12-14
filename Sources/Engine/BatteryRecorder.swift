// Records the battery's charge and the Mac's power draw for the consumption curve.
// macOS keeps no history we can read (research 003 E), so this samples once a minute and
// whenever the power source changes, and keeps a day of samples on disk.

import BarModel
import Foundation
import IOKit
import IOKit.ps

public final class BatteryRecorder {
    /// Called on the main thread after each sample.
    public var onChange: (() -> Void)?
    public private(set) var history = BatteryHistory()
    public private(set) var latest: BatterySample?
    public let available: Bool

    private let file: URL
    private var timer: Timer?
    private var source: CFRunLoopSource?
    private var unsaved = 0

    public init(directory: URL) {
        file = directory.appendingPathComponent("battery-history.json")
        available = Self.read() != nil
    }

    public func start() {
        guard available else { return }
        if let data = try? Data(contentsOf: file), let saved = try? JSONDecoder().decode(BatteryHistory.self, from: data) {
            history = saved
        }
        sample()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in self?.sample() }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            Unmanaged<BatteryRecorder>.fromOpaque(context).takeUnretainedValue().sample()
        }
        if let loop = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), loop, .defaultMode)
            source = loop
        }
    }

    public func stop() {
        timer?.invalidate()
        timer = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        if available { save() }
    }

    private func sample() {
        guard let sample = Self.read() else { return }
        latest = sample
        history.append(sample)
        unsaved += 1
        if unsaved >= 10 { save() }
        onChange?()
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(history) { try? data.write(to: file, options: .atomic) }
        unsaved = 0
    }

    /// One reading from the battery's registry entry. The Mac's whole draw is the power
    /// telemetry's system load when there is one, else voltage times current.
    public static func read(now: Date = Date()) -> BatterySample? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let entry = properties?.takeRetainedValue() as? [String: Any]
        else { return nil }
        func number(_ key: String, in dictionary: [String: Any] = entry) -> Int64? {
            (dictionary[key] as? NSNumber)?.int64Value
        }
        guard let current = number("CurrentCapacity"), let maximum = number("MaxCapacity"), maximum > 0 else { return nil }

        var watts = 0.0
        if let telemetry = entry["PowerTelemetryData"] as? [String: Any], let load = number("SystemLoad", in: telemetry), load > 0 {
            watts = Double(load) / 1000
        } else if let volts = number("Voltage"), let amps = number("InstantAmperage") ?? number("Amperage") {
            watts = abs(Double(volts) * Double(amps)) / 1_000_000
        }
        // 65535 means macOS is still estimating.
        let minutes = number("TimeRemaining").flatMap { $0 > 0 && $0 < 6000 ? Int($0) : nil }
        return BatterySample(
            time: now,
            percent: Int((Double(current) * 100 / Double(maximum)).rounded()),
            watts: watts,
            charging: entry["IsCharging"] as? Bool ?? false,
            pluggedIn: entry["ExternalConnected"] as? Bool ?? false,
            minutesLeft: minutes
        )
    }
}
