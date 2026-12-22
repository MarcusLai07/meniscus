// Plays `NoiseMaker` for the Tools widget. What it should play is handed to the sound's thread by atomics, so that its block
// takes no lock and allocates nothing.

import AVFoundation
import BarModel
import Synchronization

public final class ToolsNoise: @unchecked Sendable {
    private final class Wanted: Sendable {
        let sound = Atomic<Int>(0)
        /// The bits of a Float.
        let volume = Atomic<UInt32>(0)
    }

    private final class Maker: @unchecked Sendable {
        let state = UnsafeMutablePointer<NoiseMaker>.allocate(capacity: 1)
        init() { state.initialize(to: NoiseMaker()) }
        deinit {
            state.deinitialize(count: 1)
            state.deallocate()
        }
    }

    private let wanted = Wanted()
    private let queue = DispatchQueue(label: "noise", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var changes: NSObjectProtocol?
    /// Counts up, so that a fade that was on its way out doesn't stop what began since.
    private var spell = 0

    public init() {}

    public func play(_ sound: NoiseSound, volume: Double, failed: @escaping @MainActor () -> Void) {
        queue.async { [self] in
            spell += 1
            wanted.sound.store(sound.rawValue, ordering: .relaxed)
            wanted.volume.store(Float(volume).bitPattern, ordering: .relaxed)
            guard engine == nil else { return }
            if !begin() {
                end()
                DispatchQueue.main.async { MainActor.assumeIsolated { failed() } }
            }
        }
    }

    public func set(volume: Double) {
        queue.async { [self] in
            if engine != nil { wanted.volume.store(Float(volume).bitPattern, ordering: .relaxed) }
        }
    }

    public func fadeOut() {
        queue.async { [self] in
            spell += 1
            let mine = spell
            wanted.volume.store(Float(0).bitPattern, ordering: .relaxed)
            queue.asyncAfter(deadline: .now() + Double(NoiseMaker.fade) + 0.2) { [weak self] in
                if let self, spell == mine { end() }
            }
        }
    }

    /// At once.
    public func stop() {
        queue.sync {
            spell += 1
            end()
        }
    }

    private func begin() -> Bool {
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return false }
        let maker = Maker(), wanted = wanted
        let source = AVAudioSourceNode(format: format) { _, _, frames, buffers in
            let list = UnsafeMutableAudioBufferListPointer(buffers)
            guard list.count > 0, let data = list[0].mData else { return noErr }
            let out = UnsafeMutableBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(frames))
            maker.state.pointee.fill(out, NoiseSound(rawValue: wanted.sound.load(ordering: .relaxed)) ?? .rain,
                                     volume: Float(bitPattern: wanted.volume.load(ordering: .relaxed)), rate: Float(rate))
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        self.engine = engine
        // Headphones in or out: the engine stops itself, and begins again.
        changes = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil) { [weak self] _ in
            self?.queue.async { if let engine = self?.engine, !engine.isRunning { try? engine.start() } }
        }
        return (try? engine.start()) != nil
    }

    private func end() {
        if let changes { NotificationCenter.default.removeObserver(changes) }
        engine?.stop()
        (engine, changes) = (nil, nil)
    }
}
