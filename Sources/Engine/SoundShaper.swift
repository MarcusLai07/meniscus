// The equalizer's hands (docs/MUSIC.md §2). WebKit plays the music in a helper process and lets
// no page shape streamed sound (research/013), so this takes our own helper's sound with a
// Core Audio tap, filters it and plays it on the same output. Only our helper is ever tapped, and
// nothing is kept.
//
// It starts by listening only, with the music still playing the ordinary way, and takes over
// once something comes through. If macOS doesn't allow it, the music goes on as it was.

import Accelerate
import AppKit
import BarModel
import CoreAudio
import os

public final class SoundShaper {
    public enum State: Equatable, Sendable {
        case off
        /// Listening, with nothing heard yet: macOS may be asking the person.
        case listening
        case shaping
        /// Nothing came through in time.
        case unheard
        /// This output can't be used, or the sound can't be reached.
        case failed
    }

    /// Only a real app can: macOS asks on behalf of one, and tells its helpers apart by it.
    public static var isPossible: Bool { Bundle.main.bundleIdentifier != nil && ourHelperTest != nil }

    public private(set) var state = State.off { didSet { if state != oldValue { onState(state) } } }
    public var onState: (State) -> Void = { _ in }

    private var equalizer = Equalizer()
    private var wanted = false
    private let silent: Bool
    private var rig: Rig?
    /// Setting up waits for as long as macOS's question to the person is open, so it has a
    /// queue of its own. Taking down goes there too, to keep the order.
    private let queue = DispatchQueue(label: "menubar-fluid.sound", qos: .userInitiated)
    private var settingUp = false
    private var round = 0
    private var timer: Timer?
    private var since = Date()
    private var watchesOutput = false

    /// `silent` is for checks: everything runs, and nothing is heard.
    public init(silent: Bool = false) { self.silent = silent }

    deinit { rig?.close() }

    // MARK: Asked for

    public func apply(_ equalizer: Equalizer) {
        self.equalizer = equalizer
        if let rig { rig.renderer.set(equalizer.filters(rate: rig.renderer.rate)) }
    }

    /// On while music plays and the equalizer has something to do.
    public func run(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on
        if on { return open() }
        close()
        state = .off
    }

    // MARK: Setting up

    private func open() {
        guard Self.isPossible else { return state = .failed }
        watchOutput()
        since = Date()
        state = .listening
        timer?.invalidate()
        // The helper shows up once it plays, and is replaced if it crashes.
        timer = .scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        tick()
    }

    private func tick() {
        guard wanted, !settingUp else { return }
        let waited = Date().timeIntervalSince(since)
        guard let rig else {
            if let helper = Self.helper() { setUp(helper) } else if waited > 5 { fail(.failed) }
            return
        }
        if state == .listening {
            if rig.renderer.heard { takeOver(rig) } else if waited > 60 { fail(.unheard) }
        } else if let helper = Self.helper(), rig.helper != helper {
            restart()
        } else if Self.read(rig.device, kAudioDevicePropertyNominalSampleRate, 0.0) != rig.renderer.rate {
            // The same speakers at another rate, as when a headset turns its microphone on.
            restart()
        } else {
            timer?.fireDate = Date().addingTimeInterval(2)
        }
    }

    private func setUp(_ helper: AudioObjectID) {
        settingUp = true
        round += 1
        let round = round, silent = silent, equalizer = equalizer
        queue.async { [weak self] in
            let rig = Rig(helper, equalizer: equalizer, silent: silent)
            DispatchQueue.main.async {
                guard let self, self.round == round else {
                    self?.queue.async { rig?.close() }
                    return
                }
                self.settingUp = false
                guard let rig else { return self.fail(.failed) }
                self.rig = rig
                // The bands may have moved while macOS asked.
                self.apply(self.equalizer)
                self.since = Date()
            }
        }
    }

    /// Something came through, so it is allowed: from here on the music is heard through us only.
    private func takeOver(_ rig: Rig) {
        settingUp = true
        let round = round
        queue.async { [weak self] in
            let taken = rig.takeOver()
            DispatchQueue.main.async {
                guard let self, self.round == round else { return }
                self.settingUp = false
                taken ? (self.state = .shaping) : self.fail(.failed)
            }
        }
    }

    private func fail(_ state: State) {
        close()
        self.state = state
    }

    private func restart() {
        guard wanted else { return }
        close()
        open()
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        // Whatever is still being set up is taken down when it is done.
        round += 1
        settingUp = false
        if let rig { queue.async { rig.close() } }
        rig = nil
    }

    /// Other speakers or headphones: set up again on those.
    private func watchOutput() {
        guard !watchesOutput else { return }
        watchesOutput = true
        var address = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, .main) { [weak self] _, _ in self?.restart() }
    }

    /// The tap on our helper, and the device that joins it to the output.
    private final class Rig: @unchecked Sendable {
        let helper: AudioObjectID
        let renderer: Renderer
        private(set) var device = AudioObjectID(kAudioObjectUnknown)
        private let description: CATapDescription
        private var tap = AudioObjectID(kAudioObjectUnknown)
        private var proc: AudioDeviceIOProcID?

        /// macOS asks the person in here, the first time, and nothing goes on until they answer.
        init?(_ helper: AudioObjectID, equalizer: Equalizer, silent: Bool) {
            let description = CATapDescription(stereoMixdownOfProcesses: [helper])
            description.name = "menubar-fluid equalizer"
            description.isPrivate = true
            description.muteBehavior = .unmuted
            let output = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(kAudioObjectUnknown))
            let name = read(output, kAudioDevicePropertyDeviceUID, "" as CFString) as String
            var tap = AudioObjectID(kAudioObjectUnknown), device = AudioObjectID(kAudioObjectUnknown)
            guard !name.isEmpty, AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }
            // One device made of the output and the tap, so both run on the same clock.
            let parts: [String: Any] = [
                kAudioAggregateDeviceNameKey: "menubar-fluid equalizer", kAudioAggregateDeviceUIDKey: UUID().uuidString,
                kAudioAggregateDeviceMainSubDeviceKey: name, kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false,
                kAudioAggregateDeviceTapAutoStartKey: true,
                kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: name]],
                kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
            ]
            guard AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device) == noErr else {
                AudioHardwareDestroyProcessTap(tap)
                return nil
            }
            let rate = read(device, kAudioDevicePropertyNominalSampleRate, 0.0)
            guard rate > 0, let renderer = Renderer(rate: rate, filters: equalizer.filters(rate: rate), silent: silent) else {
                AudioHardwareDestroyAggregateDevice(device)
                AudioHardwareDestroyProcessTap(tap)
                return nil
            }
            self.helper = helper
            self.renderer = renderer
            self.description = description
            self.tap = tap
            self.device = device
            guard AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil, { _, input, _, output, _ in renderer.render(input, output) }) == noErr,
                  AudioDeviceStart(device, proc) == noErr
            else {
                close()
                return nil
            }
        }

        func takeOver() -> Bool {
            description.muteBehavior = .mutedWhenTapped
            var address = address(kAudioTapPropertyDescription), value = description
            let status = withUnsafePointer(to: &value) {
                AudioObjectSetPropertyData(tap, &address, 0, nil, UInt32(MemoryLayout<CATapDescription>.size), $0)
            }
            if status == noErr { renderer.open() }
            return status == noErr
        }

        func close() {
            if let proc {
                AudioDeviceStop(device, proc)
                AudioDeviceDestroyIOProcID(device, proc)
            }
            if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device) }
            if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
            proc = nil
            device = AudioObjectID(kAudioObjectUnknown)
            tap = AudioObjectID(kAudioObjectUnknown)
        }
    }

    /// For checks: the loudest sample in and out since the last time, and the output's rate.
    public func levels() -> (heard: Float, played: Float, rate: Double)? {
        rig.map { let peaks = $0.renderer.takePeaks(); return (peaks.0, peaks.1, $0.renderer.rate) }
    }

    // MARK: Finding our helper

    private typealias AnswersFor = @convention(c) (pid_t) -> pid_t
    /// Which app a helper belongs to. WebKit's helpers all have the same name, and no public call
    /// tells whose they are; without this one there is no equalizer rather than a wrong one.
    private static let ourHelperTest = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        .map { unsafeBitCast($0, to: AnswersFor.self) }

    private static func helper() -> AudioObjectID? {
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let ourHelperTest, AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return nil }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &all) == noErr else { return nil }
        let ours = all.filter {
            let pid = read($0, kAudioProcessPropertyPID, pid_t(0))
            return pid != getpid() && pid > 0 && ourHelperTest(pid) == getpid()
        }
        return ours.first { read($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0 } ?? ours.first
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read<Value>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: Value) -> Value {
        var address = address(selector), size = UInt32(MemoryLayout<Value>.size)
        let room = UnsafeMutablePointer<Value>.allocate(capacity: 1)
        room.initialize(to: fallback)
        defer { room.deinitialize(count: 1); room.deallocate() }
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, room) == noErr ? room.pointee : fallback
    }
}

/// Runs on Core Audio's own thread, which must never wait: no locks it could be held up by, and
/// no memory asked for.
private final class Renderer: @unchecked Sendable {
    let rate: Double
    private static let most = 8192
    private static let count = Equalizer.bands.count

    private struct Shared {
        var targets: UnsafeMutablePointer<Double>
        var changed = false, open = false, heard = false
        var peaks: (Float, Float) = (0, 0)
    }

    private let setup: vDSP_biquadm_Setup
    private let room = UnsafeMutablePointer<Float>.allocate(capacity: most * 2)
    /// What it works with between visits to `shared`.
    private let own = UnsafeMutablePointer<(open: Bool, heard: Bool, level: Float, peakIn: Float, peakOut: Float)>.allocate(capacity: 1)
    private let shared: OSAllocatedUnfairLock<Shared>
    private let targets = UnsafeMutablePointer<Double>.allocate(capacity: count * 2 * 5)
    private let silent: Bool

    init?(rate: Double, filters: [Biquad], silent: Bool) {
        let values = Self.values(filters)
        guard let setup = vDSP_biquadm_CreateSetup(values, vDSP_Length(Self.count), 2) else { return nil }
        self.rate = rate
        self.setup = setup
        self.silent = silent
        targets.initialize(from: values, count: values.count)
        own.initialize(to: (false, false, 0, 0, 0))
        room.initialize(repeating: 0, count: Self.most * 2)
        shared = OSAllocatedUnfairLock(uncheckedState: Shared(targets: targets))
    }

    deinit {
        vDSP_biquadm_DestroySetup(setup)
        room.deallocate()
        own.deallocate()
        targets.deallocate()
    }

    /// Each filter twice, for left and right.
    private static func values(_ filters: [Biquad]) -> [Double] { filters.flatMap { $0.values + $0.values } }

    var heard: Bool { shared.withLockUnchecked { $0.heard } }
    func open() { shared.withLockUnchecked { $0.open = true } }

    func set(_ filters: [Biquad]) {
        let values = Self.values(filters)
        shared.withLockUnchecked {
            $0.targets.update(from: values, count: values.count)
            $0.changed = true
        }
    }

    func takePeaks() -> (Float, Float) {
        shared.withLockUnchecked { defer { $0.peaks = (0, 0) }; return $0.peaks }
    }

    func render(_ input: UnsafePointer<AudioBufferList>, _ output: UnsafeMutablePointer<AudioBufferList>) {
        // If the app holds the lock just now, the next round, some milliseconds later, will do.
        _ = shared.withLockIfAvailableUnchecked { state in
            if state.changed {
                state.changed = false
                vDSP_biquadm_SetTargetsDouble(setup, state.targets, 0.995, 0.000001, 0, 0, vDSP_Length(Self.count), 2)
            }
            own.pointee.open = state.open
            state.heard = state.heard || own.pointee.heard
            state.peaks = (max(state.peaks.0, own.pointee.peakIn), max(state.peaks.1, own.pointee.peakOut))
            own.pointee.peakIn = 0
            own.pointee.peakOut = 0
        }
        let outputs = UnsafeMutableAudioBufferListPointer(output)
        for buffer in outputs { if let data = buffer.mData { memset(data, 0, Int(buffer.mDataByteSize)) } }
        // The output may have a microphone of its own; the tap comes after it.
        let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let tap = inputs.last, tap.mNumberChannels == 2, let samples = tap.mData?.assumingMemoryBound(to: Float.self) else { return }
        let frames = min(Int(tap.mDataByteSize) / 8, Self.most)
        guard frames > 0 else { return }

        var peak: Float = 0
        vDSP_maxmgv(samples, 1, &peak, vDSP_Length(frames * 2))
        own.pointee.peakIn = max(own.pointee.peakIn, peak)
        if peak > 0 { own.pointee.heard = true }
        guard own.pointee.open else { return }

        let left = room, right = room + Self.most
        withUnsafeTemporaryAllocation(of: UnsafePointer<Float>.self, capacity: 2) { from in
            withUnsafeTemporaryAllocation(of: UnsafeMutablePointer<Float>.self, capacity: 2) { to in
                from[0] = UnsafePointer(samples)
                from[1] = UnsafePointer(samples + 1)
                to[0] = left
                to[1] = right
                vDSP_biquadm(setup, from.baseAddress!, 2, to.baseAddress!, 1, vDSP_Length(frames))
            }
        }
        // In over a few hundredths of a second, so that taking over doesn't click.
        if own.pointee.level < 1 {
            var start = own.pointee.level, step = 1 / Float(rate * 0.03)
            let part = min(frames, Int((1 - start) / step) + 1)
            vDSP_vrampmul2(left, right, 1, &start, &step, left, right, 1, vDSP_Length(part))
            own.pointee.level = part < frames ? 1 : min(own.pointee.level + step * Float(part), 1)
        }
        vDSP_maxmgv(left, 1, &peak, vDSP_Length(frames))
        own.pointee.peakOut = max(own.pointee.peakOut, peak)
        guard !silent else { return }

        // Left and right go to the first two channels, whether they share a buffer or not.
        if outputs.reduce(0, { $0 + $1.mNumberChannels }) == 1 {
            var half: Float = 0.5
            vDSP_vasm(left, 1, right, 1, &half, left, 1, vDSP_Length(frames))
        }
        var channel = 0
        for buffer in outputs {
            guard let data = buffer.mData?.assumingMemoryBound(to: Float.self), buffer.mNumberChannels > 0 else { continue }
            let stride = Int(buffer.mNumberChannels), count = vDSP_Length(min(frames, Int(buffer.mDataByteSize) / (4 * stride)))
            for index in 0 ..< stride {
                if channel == 0 { vDSP_vadd(data + index, vDSP_Stride(stride), left, 1, data + index, vDSP_Stride(stride), count) }
                if channel == 1 { vDSP_vadd(data + index, vDSP_Stride(stride), right, 1, data + index, vDSP_Stride(stride), count) }
                channel += 1
            }
        }
    }
}
