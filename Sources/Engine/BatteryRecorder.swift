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

    /// Nothing is saved if nothing was begun: the file would lose the day it holds.
    public func stop() {
        guard let timer else { return }
        timer.invalidate()
        self.timer = nil
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode) }
        source = nil
        save()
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

    /// One reading for the history.
    public static func read(now: Date = Date()) -> BatterySample? {
        guard let entry = entry(of: "AppleSmartBattery"),
              let current = number("CurrentCapacity", in: entry), let maximum = number("MaxCapacity", in: entry), maximum > 0
        else { return nil }
        // 65535 means macOS is still estimating.
        let minutes = number("TimeRemaining", in: entry).flatMap { $0 > 0 && $0 < 6000 ? Int($0) : nil }
        return BatterySample(
            time: now,
            percent: Int((Double(current) * 100 / Double(maximum)).rounded()),
            watts: load(entry),
            charging: entry["IsCharging"] as? Bool ?? false,
            pluggedIn: entry["ExternalConnected"] as? Bool ?? false,
            minutesLeft: minutes,
            temperature: temperature(entry)
        )
    }

    /// Where the power comes from now, for the battery's panel.
    public static func power() -> PowerReading? {
        guard let entry = entry(of: "AppleSmartBattery") else { return nil }
        let telemetry = entry["PowerTelemetryData"] as? [String: Any] ?? [:]
        var adapter: PowerReading.Adapter?
        if entry["ExternalConnected"] as? Bool == true {
            let limit = (entry["AdapterDetails"] as? [String: Any]).flatMap { number("Watts", in: $0) }
            adapter = PowerReading.Adapter(watts: Double(number("SystemPowerIn", in: telemetry) ?? 0) / 1000,
                                           limit: limit.flatMap { $0 > 0 ? Int($0) : nil })
        }
        return PowerReading(
            system: load(entry),
            adapter: adapter,
            battery: number("BatteryPower", in: telemetry).map { Double($0) / 1000 } ?? flow(entry),
            charging: entry["IsCharging"] as? Bool ?? false,
            temperature: temperature(entry),
            cycles: number("CycleCount", in: entry).map(Int.init)
        )
    }

    /// The battery's health in percent as macOS works it out, the figure in System Settings: its
    /// power report has it and the registry doesn't. Asked once a day, off the main thread.
    @MainActor public static func health(_ done: @escaping @MainActor (Int) -> Void) {
        if let lastHealth, Date().timeIntervalSince(lastHealth.read) < 24 * 3600 { return done(lastHealth.percent) }
        DispatchQueue.global(qos: .userInitiated).async {
            let report = Process(), output = Pipe()
            report.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
            report.arguments = ["SPPowerDataType", "-json"]
            report.standardOutput = output
            report.standardError = FileHandle.nullDevice
            guard (try? report.run()) != nil else { return }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            guard let sections = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["SPPowerDataType"] as? [[String: Any]],
                  let text = sections.lazy.compactMap({ ($0["sppower_battery_health_info"] as? [String: Any])?["sppower_battery_health_maximum_capacity"] as? String }).first,
                  let percent = Int(text.filter(\.isNumber))
            else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    lastHealth = (percent, Date())
                    done(percent)
                }
            }
        }
    }

    @MainActor private static var lastHealth: (percent: Int, read: Date)?

    private static func entry(of kind: String) -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kind))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return nil }
        return properties?.takeRetainedValue() as? [String: Any]
    }

    private static func number(_ key: String, in dictionary: [String: Any]) -> Int64? {
        (dictionary[key] as? NSNumber)?.int64Value
    }

    /// The Mac's whole draw: the power telemetry's system load when there is one, else what the battery gives.
    private static func load(_ entry: [String: Any]) -> Double {
        if let telemetry = entry["PowerTelemetryData"] as? [String: Any], let load = number("SystemLoad", in: telemetry), load > 0 {
            return Double(load) / 1000
        }
        return abs(flow(entry))
    }

    /// Voltage times current: into the battery, or out of it below zero.
    private static func flow(_ entry: [String: Any]) -> Double {
        guard let volts = number("Voltage", in: entry), let amps = number("InstantAmperage", in: entry) ?? number("Amperage", in: entry) else { return 0 }
        return Double(volts) * Double(amps) / 1_000_000
    }

    /// In hundredths of a degree, with the battery itself on older systems and with its pack on macOS 27.
    private static func temperature(_ entry: [String: Any]) -> Double? {
        let pack = self.entry(of: "AppleSmartBatteryPack")?["BatteryData"] as? [String: Any]
        guard let raw = number("Temperature", in: entry) ?? pack.flatMap({ number("Temperature", in: $0) }), raw > 0, raw < 10000 else { return nil }
        return Double(raw) / 100
    }
}
