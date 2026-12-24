// The Mac's microphone, for Calls and Tools (docs/WIDGETS.md): whether it is muted for every app, and which apps use it now.
// Reading who uses it, and muting it, needs no permission; nothing here hears anything.

import BarModel
import CoreAudio
import Foundation

@MainActor
public final class Microphone {
    /// One for the app, so that both widgets tell the same and it is unmuted once.
    public static let shared = Microphone()

    /// Muted for every app. Nil: this microphone has no switch, or there is none.
    public private(set) var isMuted: Bool?
    /// The bundle identifiers of the apps that record now, this one left out. Helpers too: a browser's may be one.
    public private(set) var users: Set<String> = []

    private var listeners: [ObjectIdentifier: () -> Void] = [:]
    private var timer: Timer?
    /// It isn't left muted when nothing of ours shows that any more. Kept in the settings too, for after a crash.
    private var hold = MicrophoneHold() { didSet { if hold != oldValue { keep() } } }

    private init() {}

    /// Tells `owner` of every change, until `forget`. Whether it is muted is known at once, who uses it a moment later.
    public func listen(_ owner: AnyObject, _ changed: @escaping () -> Void) {
        listeners[ObjectIdentifier(owner)] = changed
        guard timer == nil else { return }
        isMuted = Self.device().flatMap(Self.muted)
        ProcessWatch.shared.start { [weak self] in self?.read() }
        // CoreAudio tells of most changes. This look finds the rest: its switch used elsewhere.
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.read() } }
        timer?.tolerance = 0.5
        read()
    }

    public func forget(_ owner: AnyObject) {
        listeners[ObjectIdentifier(owner)] = nil
        guard listeners.isEmpty else { return }
        timer?.invalidate()
        ProcessWatch.shared.stop()
        (timer, users) = (nil, [])
        if let last = hold.letGo() { Self.set(last, false) }
    }

    /// At the start, after a run that ended without stopping. A mute it left is ours again if a widget shows it, as a call may
    /// be going on; without one nobody would look for it here, and it goes.
    public func takeUpLeftover() {
        guard hold.device == nil, let id = UserDefaults.standard.string(forKey: Self.key) else { return }
        guard let device = Self.device(called: id), Self.muted(device) == true else { return UserDefaults.standard.removeObject(forKey: Self.key) }
        hold = MicrophoneHold(device)
        if listeners.isEmpty, let last = hold.letGo() { Self.set(last, false) }
    }

    private static let key = "microphoneMuted"

    private func keep() {
        if let id = hold.device.flatMap(Self.name) { UserDefaults.standard.set(id, forKey: Self.key) } else { UserDefaults.standard.removeObject(forKey: Self.key) }
    }

    /// False when macOS didn't let it.
    @discardableResult public func mute(_ on: Bool) -> Bool {
        guard let device = Self.device(), Self.set(device, on) else { return false }
        if let other = on ? hold.muted(device) : hold.unmuted(device) { Self.set(other, false) }
        take(Self.muted(device), users)
        return isMuted == on
    }

    /// Asking about every process takes 10 ms, and at times 60: not on the main thread.
    private func read() {
        ProcessWatch.queue.async {
            let device = Self.device(), users = Self.recording()
            DispatchQueue.main.async { MainActor.assumeIsolated { self.found(device, users) } }
        }
    }

    private func found(_ device: AudioObjectID?, _ users: Set<String>) {
        guard timer != nil else { return }
        if case let .move(from, to) = hold.look(now: device, stillMuted: hold.device.flatMap(Self.muted)) {
            Self.set(from, false)
            if let to, !Self.set(to, true) { _ = hold.letGo() }
        }
        // Asked here, as it may have been switched since the look began.
        take(device.flatMap(Self.muted), users)
    }

    private func take(_ isMuted: Bool?, _ users: Set<String>) {
        guard (isMuted, users) != (self.isMuted, self.users) else { return }
        (self.isMuted, self.users) = (isMuted, users)
        listeners.values.forEach { $0() }
    }

    // MARK: CoreAudio

    fileprivate nonisolated static func address(_ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: what, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private nonisolated static func number(_ object: AudioObjectID, _ what: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(what, scope), value: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    nonisolated static func device() -> AudioObjectID? {
        number(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultInputDevice).flatMap { $0 == kAudioObjectUnknown ? nil : $0 }
    }

    nonisolated static func muted(_ device: AudioObjectID) -> Bool? {
        var address = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput), settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(device, &address), AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue else { return nil }
        return number(device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput).map { $0 != 0 }
    }

    @discardableResult private nonisolated static func set(_ device: AudioObjectID, _ muted: Bool) -> Bool {
        var address = address(kAudioDevicePropertyMute, kAudioDevicePropertyScopeInput), value: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }

    /// What macOS calls it from one start to the next, unlike its number.
    private nonisolated static func name(_ device: AudioObjectID) -> String? {
        var address = address(kAudioDevicePropertyDeviceUID), name: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private nonisolated static func device(called name: String) -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyTranslateUIDToDevice), uid = name as CFString, device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let done = withUnsafePointer(to: &uid) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return done == noErr && device != kAudioObjectUnknown ? device : nil
    }

    fileprivate nonisolated static func processes() -> [AudioObjectID] {
        var list = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &list, 0, nil, &size) == noErr, size > 0 else { return [] }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &list, 0, nil, &size, &processes) == noErr else { return [] }
        return Array(processes.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    /// Whether any other process records now, one without a bundle identifier too, such as a call's helper: `recording`
    /// leaves those out. Slow: see `read`.
    public nonisolated static func anyoneRecording() -> Bool {
        let own = UInt32(getpid())
        return processes().contains { number($0, kAudioProcessPropertyIsRunningInput) == 1 && number($0, kAudioProcessPropertyPID) != own }
    }

    /// Who records now. Slow: see `read`.
    public nonisolated static func recording() -> Set<String> {
        let own = getpid()
        return Set(processes().compactMap { process in
            guard number(process, kAudioProcessPropertyIsRunningInput) == 1, number(process, kAudioProcessPropertyPID) != UInt32(own) else { return nil }
            var address = address(kAudioProcessPropertyBundleID), name: Unmanaged<CFString>?, size = UInt32(MemoryLayout<CFString?>.size)
            guard AudioObjectGetPropertyData(process, &address, 0, nil, &size, &name) == noErr, let name = name?.takeRetainedValue() as String?, !name.isEmpty else { return nil }
            return name
        })
    }
}

/// Tells when a process begins or stops recording, or comes or goes, and when another microphone is in use. Everything here runs
/// on its queue. There is one for as long as the app runs, so that CoreAudio can never call one that is gone.
///
/// With plain functions: a listener given as a Swift closure is wrapped anew at every call, so CoreAudio doesn't know it again and
/// never takes it off, though it says that it did.
private final class ProcessWatch: @unchecked Sendable {
    static let shared = ProcessWatch()
    static let queue = DispatchQueue(label: "meniscus.microphone", qos: .utility)

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static let heard: AudioObjectPropertyListenerProc = { _, _, _, watch in
        guard let watch else { return noErr }
        let shared = Unmanaged<ProcessWatch>.fromOpaque(watch).takeUnretainedValue()
        ProcessWatch.queue.async { shared.tell() }
        return noErr
    }

    /// Nil while it is stopped.
    private var changed: (@MainActor () -> Void)?
    private var watched: Set<AudioObjectID> = []

    func start(_ changed: @escaping @MainActor () -> Void) {
        Self.queue.async { [self] in
            guard self.changed == nil else { return self.changed = changed }
            self.changed = changed
            for what in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultInputDevice] { listen(Self.system, what, true) }
            follow()
        }
    }

    func stop() {
        Self.queue.async { [self] in
            guard changed != nil else { return }
            changed = nil
            for what in [kAudioHardwarePropertyProcessObjectList, kAudioHardwarePropertyDefaultInputDevice] { listen(Self.system, what, false) }
            for process in watched { listen(process, kAudioProcessPropertyIsRunningInput, false) }
            watched = []
        }
    }

    private func listen(_ object: AudioObjectID, _ what: AudioObjectPropertySelector, _ on: Bool) {
        var address = Microphone.address(what)
        let own = Unmanaged.passUnretained(self).toOpaque()
        if on { AudioObjectAddPropertyListener(object, &address, Self.heard, own) } else { AudioObjectRemovePropertyListener(object, &address, Self.heard, own) }
    }

    private func tell() {
        guard let changed else { return }
        follow()
        DispatchQueue.main.async { MainActor.assumeIsolated { changed() } }
    }

    /// One that is gone took its listener with it.
    private func follow() {
        let now = Set(Microphone.processes())
        for process in now.subtracting(watched) { listen(process, kAudioProcessPropertyIsRunningInput, true) }
        watched = now
    }
}
