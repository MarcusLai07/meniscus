// The Mac's own counters, for the System widget (docs/WIDGETS.md). Reads only, and needs no permission. The heat sensors are
// undocumented: looked up by name each time, and simply absent where macOS doesn't have them.

import AppKit
import BarModel
import Darwin
import IOKit

public struct SystemReading: Sendable {
    public var time: Date
    /// 0 to 1. Nil until there are two readings, or where macOS doesn't say.
    public var cpu: Double?, graphics: Double?
    /// In bytes.
    public var memory: (used: Double, all: Double)?
    /// How short of memory macOS says it is, 0, 0.5 or 1. A Mac at ease fills most of it, so how full it is says little.
    public var pressure: Double?
    public var disk: (free: Double, all: Double)?
    /// In bytes a second.
    public var network: (down: Double, up: Double)?
    public var heat = HeatLevel.normal
    public var temperatures = Temperatures()

    public init(time: Date) { self.time = time }
}

/// What one app and its helpers take.
public struct AppLoad: Identifiable, Sendable {
    /// Where the app is.
    public var id: String
    public var name: String
    /// Of all processors together, 0 to 1.
    public var cpu: Double
    public var memory: Double

    public init(id: String, name: String, cpu: Double, memory: Double) { (self.id, self.name, self.cpu, self.memory) = (id, name, cpu, memory) }
}

/// Reads on a queue of its own, and tells on the main one.
public final class SystemReader: @unchecked Sendable {
    /// Every so many seconds. `sensors` and `apps` take a moment each, so only while they are looked at.
    public struct Pace: Equatable, Sendable {
        /// `sensors`: how old the temperatures may be, as asking for them takes 50 ms; nil: they aren't asked for.
        public var every: TimeInterval, sensors: TimeInterval?, apps: Bool
        public init(every: TimeInterval, sensors: TimeInterval?, apps: Bool) { (self.every, self.sensors, self.apps) = (every, sensors, apps) }
    }

    private let queue = DispatchQueue(label: "system", qos: .utility)
    private var timer: DispatchSourceTimer?
    private var pace = Pace(every: 4, sensors: nil, apps: false)
    private var ticks: CPUTicks?, bytes: (NetworkBytes, Date)?, disk: ((free: Double, all: Double), Date)?
    private var spent: (time: Date, by: [pid_t: UInt64])?
    private var warmth: (Temperatures, Date)?
    private let tell: @MainActor (SystemReading, [AppLoad]?) -> Void

    public init(_ tell: @escaping @MainActor (SystemReading, [AppLoad]?) -> Void) { self.tell = tell }

    public func start(_ pace: Pace) {
        queue.async { [self] in
            guard timer == nil || pace != self.pace else { return }
            self.pace = pace
            // What was spent since the last visit says nothing about now.
            if !pace.apps { spent = nil }
            timer?.cancel()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now(), repeating: pace.every, leeway: .milliseconds(200))
            timer.setEventHandler { [weak self] in self?.read() }
            timer.resume()
            self.timer = timer
        }
    }

    public func stop() {
        queue.async { [self] in
            timer?.cancel()
            (timer, ticks, bytes, spent, warmth) = (nil, nil, nil, nil, nil)
        }
    }

    private func read() {
        let now = Date()
        var reading = SystemReading(time: now)
        if let next = Self.ticks() {
            reading.cpu = ticks.flatMap { next.load(since: $0) }
            ticks = next
        }
        if let next = Self.bytes() {
            reading.network = bytes.flatMap { next.rate(since: $0.0, over: now.timeIntervalSince($0.1)) }
            bytes = (next, now)
        }
        // It hardly changes, and macOS takes its time to work out what it could clear.
        if disk == nil || now.timeIntervalSince(disk!.1) > 60 { disk = Self.disk().map { ($0, now) } }
        reading.disk = disk?.0
        reading.memory = Self.memory()
        reading.pressure = Self.pressure()
        reading.graphics = Self.graphics()
        reading.heat = HeatLevel(rawValue: ProcessInfo.processInfo.thermalState.rawValue) ?? .normal
        if let age = pace.sensors {
            if warmth == nil || now.timeIntervalSince(warmth!.1) >= age - 1 { warmth = (Temperatures(HeatSensors.read()), now) }
            reading.temperatures = warmth!.0
        }
        let apps = pace.apps ? apps(now) : nil
        DispatchQueue.main.async { [tell, reading] in MainActor.assumeIsolated { tell(reading, apps) } }
    }

    // MARK: Counters

    public static func ticks() -> CPUTicks? {
        var info = host_cpu_load_info(), count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let done = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count) } }
        guard done == KERN_SUCCESS else { return nil }
        // User, system, idle, nice.
        return CPUTicks(busy: UInt64(info.cpu_ticks.0) + UInt64(info.cpu_ticks.1) + UInt64(info.cpu_ticks.3), idle: UInt64(info.cpu_ticks.2))
    }

    /// As Activity Monitor adds up Memory Used: the apps', what can't be moved out, and what is compressed.
    public static func memory() -> (used: Double, all: Double)? {
        var info = vm_statistics64(), count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, host) }
        let done = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(host, HOST_VM_INFO64, $0, &count) } }
        guard done == KERN_SUCCESS else { return nil }
        let pages = Double(info.internal_page_count) - Double(info.purgeable_count) + Double(info.wire_count) + Double(info.compressor_page_count)
        return (max(pages, 0) * Double(getpagesize()), Double(ProcessInfo.processInfo.physicalMemory))
    }

    /// As Activity Monitor colours it: normal, warning, critical.
    public static func pressure() -> Double? {
        var level: Int32 = 0, size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 else { return nil }
        return level >= 4 ? 1 : level >= 2 ? 0.5 : 0
    }

    public static func disk() -> (free: Double, all: Double)? {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        guard let values = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = values.volumeAvailableCapacityForImportantUsage, let all = values.volumeTotalCapacity, all > 0 else { return nil }
        return (Double(free), Double(all))
    }

    /// How busy the graphics processor is, where its driver says so.
    public static func graphics() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var most: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let all = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            if let percent = all?["Device Utilization %"] as? NSNumber { most = max(most ?? 0, min(percent.doubleValue / 100, 1)) }
        }
        return most
    }

    /// Of the real interfaces: what goes through a tunnel goes through one of them as well.
    public static func bytes() -> NetworkBytes? {
        var path: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&path, 6, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&path, 6, &buffer, &size, nil, 0) == 0 else { return nil }
        var total = NetworkBytes(received: 0, sent: 0), at = 0
        buffer.withUnsafeBytes { raw in
            while at + MemoryLayout<if_msghdr>.size <= size {
                let head = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr.self)
                guard head.ifm_msglen > 0 else { break }
                if Int32(head.ifm_type) == RTM_IFINFO2, at + MemoryLayout<if_msghdr2>.size <= size {
                    let message = raw.loadUnaligned(fromByteOffset: at, as: if_msghdr2.self)
                    // Ethernet and Wi-Fi.
                    if message.ifm_data.ifi_type == UInt8(IFT_ETHER) {
                        total.received += message.ifm_data.ifi_ibytes
                        total.sent += message.ifm_data.ifi_obytes
                    }
                }
                at += Int(head.ifm_msglen)
            }
        }
        return total
    }

    // MARK: Which apps

    /// The person's own processes, each with the app it is in: helpers count with theirs.
    /// Nil the first time, as there is nothing yet to count from.
    private func apps(_ now: Date) -> [AppLoad]? {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 50)
        // On its own line, or what is cut off is a copy from before it was filled.
        let count = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        pids = Array(pids.prefix(Int(max(count, 0))))
        var timebase = mach_timebase_info()
        mach_timebase_info(&timebase)
        let before = spent, wall = before.map { now.timeIntervalSince($0.time) } ?? 0, cores = Double(ProcessInfo.processInfo.activeProcessorCount)
        var by: [pid_t: UInt64] = [:], all: [String: AppLoad] = [:]
        for pid in pids where pid > 0 {
            var usage = rusage_info_v4()
            let done = withUnsafeMutablePointer(to: &usage) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
            guard done == 0, let path = Self.app(of: pid) else { continue }
            let ticks = usage.ri_user_time + usage.ri_system_time
            by[pid] = ticks
            let used = before?.by[pid].flatMap { ticks >= $0 ? Double(ticks - $0) * Double(timebase.numer) / Double(timebase.denom) / 1e9 : nil } ?? 0
            var app = all[path] ?? AppLoad(id: path, name: FileManager.default.displayName(atPath: path).replacingOccurrences(of: ".app", with: ""), cpu: 0, memory: 0)
            app.cpu += wall > 0 ? used / wall / cores : 0
            app.memory += Double(usage.ri_phys_footprint)
            all[path] = app
        }
        spent = (now, by)
        return before == nil ? nil : Array(all.values)
    }

    private static func app(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
        guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
        let path = String(cString: buffer)
        return path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" }
    }
}

/// The sensors in the chip and the battery, by way of functions macOS doesn't document.
enum HeatSensors {
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<CFTypeRef>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double

    static func read() -> [(name: String, degrees: Double)] {
        func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) } }
        guard let create = find("IOHIDEventSystemClientCreate", Create.self), let match = find("IOHIDEventSystemClientSetMatching", Match.self),
              let services = find("IOHIDEventSystemClientCopyServices", Services.self), let property = find("IOHIDServiceClientCopyProperty", Property.self),
              let event = find("IOHIDServiceClientCopyEvent", Event.self), let value = find("IOHIDEventGetFloatValue", Value.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue() else { return [] }
        // Apple's own page of sensors, and there the temperatures.
        _ = match(client, ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5] as CFDictionary)
        return ((services(client)?.takeRetainedValue() as? [AnyObject]) ?? []).compactMap { service in
            guard let name = property(service, "Product" as CFString)?.takeRetainedValue() as? String,
                  let event = event(service, 15, 0, 0)?.takeRetainedValue() else { return nil }
            return (name, value(event, 15 << 16))
        }
    }
}
