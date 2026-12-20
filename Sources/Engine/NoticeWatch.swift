// What the dock's notices tell of (docs/DOCK.md, "Notices"): the volume, sound devices, Caps Lock, the input source and the battery.
// Devices come from the sound system, so nothing is asked about Bluetooth. Nothing here is read on a timer.

import AppKit
import AudioToolbox
import BarModel
import Carbon
import IOKit.ps

public final class NoticeWatch {
    /// On the main thread.
    public var onNotice: (DockNotice) -> Void = { _ in }

    private var running = false
    private var devices: [SoundDevice] = [], output = HAL.none
    private var volume: (level: Double, muted: Bool)?
    private var capsLock = false, input = "", charge: Int?
    private var monitors: [Any] = [], sources: NSObjectProtocol?, power: CFRunLoopSource?
    /// What the sound system holds on to. It may call once more after it was told not to, so this is never let go.
    private lazy var context = Unmanaged.passRetained(Ear(self)).toOpaque()

    private final class Ear {
        weak var watch: NoticeWatch?
        init(_ watch: NoticeWatch) { self.watch = watch }
    }

    private static let heard: AudioObjectPropertyListenerProc = { object, _, _, context in
        guard let context else { return noErr }
        let ear = Unmanaged<Ear>.fromOpaque(context).takeUnretainedValue()
        DispatchQueue.main.async { ear.watch?.soundChanged(of: object) }
        return noErr
    }

    public init() {}

    public func start() {
        guard !running else { return }
        running = true
        devices = Self.read()
        (output, volume) = (HAL.output, Self.volume(of: HAL.output))
        listen(true, to: HAL.system, Self.systemWide)
        listen(true, to: output, Self.ofOutput)

        capsLock = NSEvent.modifierFlags.contains(.capsLock)
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] in self?.keys($0.modifierFlags) },
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
                self?.keys(event.modifierFlags)
                return event
            },
        ].compactMap { $0 }
        input = Self.inputSource()
        sources = DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            let now = Self.inputSource()
            if now != self.input, !now.isEmpty { self.onNotice(.input(now)) }
            self.input = now
        }
        charge = BatteryRecorder.read()?.percent
        let own = Unmanaged.passUnretained(self).toOpaque()
        power = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            Unmanaged<NoticeWatch>.fromOpaque(context).takeUnretainedValue().powerChanged()
        }, own)?.takeRetainedValue()
        if let power { CFRunLoopAddSource(CFRunLoopGetMain(), power, .commonModes) }
    }

    public func stop() {
        guard running else { return }
        running = false
        listen(false, to: HAL.system, Self.systemWide)
        listen(false, to: output, Self.ofOutput)
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let sources { DistributedNotificationCenter.default().removeObserver(sources) }
        if let power { CFRunLoopRemoveSource(CFRunLoopGetMain(), power, .commonModes) }
        (sources, power) = (nil, nil)
    }

    deinit { stop() }

    // MARK: Sound

    private static let systemWide = [HAL.address(kAudioHardwarePropertyDevices), HAL.address(kAudioHardwarePropertyDefaultOutputDevice)]
    private static let ofOutput = [kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioDevicePropertyMute].map {
        AudioObjectPropertyAddress(mSelector: $0, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    /// With a function rather than a block: a block can't be taken away again from Swift (research 019).
    private func listen(_ on: Bool, to object: AudioObjectID, _ addresses: [AudioObjectPropertyAddress]) {
        guard object != HAL.none else { return }
        for var address in addresses where AudioObjectHasProperty(object, &address) {
            if on { AudioObjectAddPropertyListener(object, &address, Self.heard, context) } else { AudioObjectRemovePropertyListener(object, &address, Self.heard, context) }
        }
    }

    private func soundChanged(of object: AudioObjectID) {
        guard running else { return }
        if object == HAL.system {
            let now = Self.read()
            for name in SoundDevice.connected(before: devices, now: now) { onNotice(.connected(name)) }
            devices = now
            let next = HAL.output
            guard next != output else { return }
            listen(false, to: output, Self.ofOutput)
            output = next
            listen(true, to: output, Self.ofOutput)
            volume = Self.volume(of: output)
            if let device = now.first(where: { $0.id == next }), !device.isOurs, !device.name.isEmpty { onNotice(.output(device.name)) }
        } else if object == output {
            guard let now = Self.volume(of: output), now.level != volume?.level || now.muted != volume?.muted else { return }
            volume = now
            onNotice(.volume(now.level, muted: now.muted))
        }
    }

    private static func read() -> [SoundDevice] {
        HAL.devices().map { device in
            let kind = HAL.read(device, kAudioDevicePropertyTransportType, UInt32(0))
            return SoundDevice(id: device, name: HAL.read(device, kAudioObjectPropertyName, "" as CFString) as String,
                               isOurs: [kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate, kAudioDeviceTransportTypeVirtual].contains(kind))
        }
    }

    /// Nil for one whose volume macOS can't set, as many displays'.
    private static func volume(of device: AudioObjectID) -> (level: Double, muted: Bool)? {
        func read<Value: BitwiseCopyable>(_ index: Int, _ value: Value) -> Value? {
            var address = ofOutput[index], value = value, size = UInt32(MemoryLayout<Value>.size)
            guard AudioObjectHasProperty(device, &address) else { return nil }
            return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
        }
        guard device != HAL.none, let level = read(0, Float32(0)) else { return nil }
        return (Double(level), (read(1, UInt32(0)) ?? 0) != 0)
    }

    // MARK: Keys and power

    private func keys(_ flags: NSEvent.ModifierFlags) {
        let now = flags.contains(.capsLock)
        guard now != capsLock else { return }
        capsLock = now
        onNotice(.capsLock(now))
    }

    private static func inputSource() -> String {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), let name = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) else { return "" }
        return Unmanaged<CFString>.fromOpaque(name).takeUnretainedValue() as String
    }

    private func powerChanged() {
        guard running, let now = BatteryRecorder.read() else { return }
        if DockNotice.batteryLow(from: charge, to: now.percent, charging: now.charging || now.pluggedIn) { onNotice(.battery(now.percent)) }
        charge = now.percent
    }
}
