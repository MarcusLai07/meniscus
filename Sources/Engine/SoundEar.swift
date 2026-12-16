// What the Visualizer hears (docs/VISUALIZER.md §2): the sound of every app, taken with a Core Audio tap
// and turned into loudness from bass to treble. The last few hundredths of a second are all there ever
// is of it; nothing is kept, and nothing is played or changed.
//
// macOS asks the person once, but shows no recording dot for this (research/018). So it is for us to listen
// only while some app plays something and there is light to see.

import Accelerate
import AppKit
import BarModel
import CoreAudio
import os

public final class SoundEar {
    /// Only a real app can: macOS asks the person on behalf of one.
    public static var isPossible: Bool { Bundle.main.bundleIdentifier != nil }

    public private(set) var isListening = false { didSet { if isListening != oldValue { onChange() } } }
    public var onChange: () -> Void = {}

    /// An app plays and only silence comes through: it plays nothing, or macOS doesn't allow us to hear it.
    public private(set) var hearsNothing = false
    private var everHeard = false

    private var wanted = false
    private var tap: Tap?
    /// Setting up waits for as long as macOS's question to the person is open.
    private let queue = DispatchQueue(label: "menubar-fluid.ear", qos: .userInitiated)
    private var settingUp = false
    private var round = 0
    private var timer: Timer?
    private var output = HAL.none
    private var watchesSystem = false
    private let runs = HAL.Runs()

    /// When something was last heard, and who plays.
    private var heard = Date(), players: Set<AudioObjectID> = []
    /// An app can hold the sound open and play nothing. Then there is nothing to listen to until another one
    /// starts or this has passed.
    private var restsUntil: Date?
    private static let patience = 30.0

    public init() {}

    deinit { tap?.close() }

    /// On while there is something to see.
    public func run(_ on: Bool) {
        guard on != wanted else { return }
        wanted = on && Self.isPossible
        restsUntil = nil
        wanted ? watch() : unwatch()
    }

    /// Each band's mean power over the last moment, or nil while not listening.
    public func powers() -> [Double]? {
        guard let powers = tap?.powers() else { return nil }
        if powers.contains(where: { $0 > 1e-9 }) {
            (heard, everHeard) = (Date(), true)
            if hearsNothing {
                hearsNothing = false
                DispatchQueue.main.async { [weak self] in self?.onChange() }
            }
        }
        return powers
    }

    // MARK: When

    /// Core Audio says when the output starts and stops, so nothing is done while the Mac is quiet.
    private func watch() {
        if !watchesSystem {
            watchesSystem = true
            var address = HAL.address(kAudioHardwarePropertyDefaultOutputDevice)
            AudioObjectAddPropertyListenerBlock(HAL.system, &address, .main) { [weak self] _, _ in
                guard let self, wanted else { return }
                close()
                unwatch()
                watch()
            }
        }
        output = HAL.output
        runs.follow([output], on: .main) { [weak self] in self?.look() }
        look()
    }

    private func unwatch() {
        timer?.invalidate()
        timer = nil
        close()
    }

    private func look() {
        guard wanted else { return }
        let running = HAL.read(output, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0
        if !running, tap == nil, !settingUp {
            timer?.invalidate()
            timer = nil
            return
        }
        if timer == nil {
            timer = .scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.look() }
            timer?.tolerance = 0.2
        }
        let now = Set(HAL.processes().filter { HAL.read($0, kAudioProcessPropertyIsRunningOutput, UInt32(0)) != 0 })
        if !now.subtracting(players).isEmpty { restsUntil = nil }
        players = now
        if now.isEmpty { return close() }
        if let tap {
            if HAL.read(tap.device, kAudioDevicePropertyNominalSampleRate, 0.0) != tap.rate { return close() }
            if Date().timeIntervalSince(heard) > Self.patience {
                // One that fell silent after a song says nothing about what macOS allows.
                hearsNothing = !everHeard
                restsUntil = Date().addingTimeInterval(Self.patience)
                close()
            }
        } else if !settingUp, restsUntil ?? .distantPast < Date() {
            // Coming back to one that was silent, a moment is enough to tell.
            heard = restsUntil == nil ? Date() : Date().addingTimeInterval(2 - Self.patience)
            open()
        }
    }

    private func open() {
        settingUp = true
        round += 1
        let round = round
        queue.async { [weak self] in
            let tap = Tap()
            DispatchQueue.main.async {
                guard let self, self.round == round else {
                    self?.queue.async { tap?.close() }
                    return
                }
                self.settingUp = false
                guard let tap else { return self.restsUntil = Date().addingTimeInterval(Self.patience) }
                self.heard = max(self.heard, Date().addingTimeInterval(2 - Self.patience))
                self.tap = tap
                self.isListening = true
            }
        }
    }

    private func close() {
        // Whatever is still being set up is taken down when it is done.
        round += 1
        settingUp = false
        if let tap { queue.async { tap.close() } }
        tap = nil
        isListening = false
    }

    /// For checks: how many apps play now, and whether it rests from a silent one.
    public var standing: String { "\(players.count) playing, \(isListening ? "listening" : settingUp ? "setting up" : restsUntil == nil ? "waiting" : "resting")" }
}

/// The tap, and the last moment of what came through it.
private final class Tap: @unchecked Sendable {
    private static let size = 2048
    let rate: Double
    private(set) var device: AudioObjectID
    private var tap: AudioObjectID
    private var proc: AudioDeviceIOProcID?

    /// A ring of the last samples. Core Audio's thread must never wait, so it skips a turn if the app is reading.
    private struct Ring { var at = 0 }
    private let ring = OSAllocatedUnfairLock(initialState: Ring())
    private let samples = UnsafeMutablePointer<Float>.allocate(capacity: size)
    private let transform: vDSP.FFT<DSPSplitComplex>
    private let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: size, isHalfWindow: false)
    private let steps: [Range<Int>]

    init?() {
        // Not muted, not shared with other apps, and in mono.
        let description = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        description.name = "menubar-fluid visualizer"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        // Without the output: with it, a headset's own microphone would come along.
        guard let transform = vDSP.FFT(log2n: 11, radix: .radix2, ofType: DSPSplitComplex.self),
              let (tap, device) = HAL.join(description, name: "menubar-fluid visualizer", withOutput: false) else { return nil }
        let rate = HAL.read(device, kAudioDevicePropertyNominalSampleRate, 0.0)
        (self.tap, self.device, self.rate, self.transform) = (tap, device, rate, transform)
        steps = Spectrum.steps(rate: max(rate, 8000), size: Self.size)
        samples.initialize(repeating: 0, count: Self.size)
        guard rate > 0,
              AudioDeviceCreateIOProcIDWithBlock(&proc, device, nil, { [unowned self] _, input, _, _, _ in take(input) }) == noErr,
              AudioDeviceStart(device, proc) == noErr
        else {
            close()
            return nil
        }
    }

    deinit { samples.deallocate() }

    func close() {
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        if device != HAL.none { AudioHardwareDestroyAggregateDevice(device) }
        if tap != HAL.none { AudioHardwareDestroyProcessTap(tap) }
        (proc, device, tap) = (nil, HAL.none, HAL.none)
    }

    private func take(_ input: UnsafePointer<AudioBufferList>) {
        guard let buffer = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input)).last, buffer.mNumberChannels > 0,
              let from = buffer.mData?.assumingMemoryBound(to: Float.self) else { return }
        let stride = Int(buffer.mNumberChannels), frames = Int(buffer.mDataByteSize) / (4 * stride), skipped = max(frames - Self.size, 0)
        ring.withLockIfAvailableUnchecked { ring in
            for frame in skipped ..< frames {
                samples[ring.at] = from[frame * stride]
                ring.at = (ring.at + 1) % Self.size
            }
        }
    }

    func powers() -> [Double] {
        var last = [Float](repeating: 0, count: Self.size)
        ring.withLockUnchecked { ring in
            for index in 0 ..< Self.size { last[index] = samples[(ring.at + index) % Self.size] }
        }
        vDSP.multiply(last, window, result: &last)
        let half = Self.size / 2
        var real = [Float](repeating: 0, count: half), imaginary = real, squares = real
        real.withUnsafeMutableBufferPointer { real in
            imaginary.withUnsafeMutableBufferPointer { imaginary in
                var split = DSPSplitComplex(realp: real.baseAddress!, imagp: imaginary.baseAddress!)
                last.withUnsafeBytes { vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(half)) }
                transform.forward(input: split, output: &split)
                vDSP_zvmags(&split, 1, &squares, 1, vDSP_Length(half))
            }
        }
        // A full-scale tone comes out of this window and transform as half the size, squared.
        let whole = Float(half) * Float(half)
        return steps.map { range in Double(range.reduce(Float(0)) { $0 + squares[$1] } / Float(range.count) / whole) }
    }
}
