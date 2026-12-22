// A voice memo for the Tools widget: the microphone into an m4a. The permission is asked only by `requestAccess`, which the
// widget calls from a click.

import AVFoundation

public final class ToolsRecorder: @unchecked Sendable {
    public enum Access: Sendable { case allowed, notAsked, denied }

    /// Never asks.
    public static var access: Access {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    public static func requestAccess(_ done: @escaping @MainActor (Bool) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { allowed in
            DispatchQueue.main.async { MainActor.assumeIsolated { done(allowed) } }
        }
    }

    /// A microphone can take a second to start, so it is not the main thread's to wait for.
    private let queue = DispatchQueue(label: "memo", qos: .userInitiated)
    private var recorder: AVAudioRecorder?

    public init() {}

    public func start(to url: URL, done: @escaping @MainActor (Bool) -> Void) {
        queue.async { [self] in
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100, AVNumberOfChannelsKey: 1,
                                           AVEncoderAudioQualityKey: AVAudioQuality.high.rawValue]
            var started = false
            if recorder == nil, Self.access == .allowed, (try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)) != nil,
               let new = try? AVAudioRecorder(url: url, settings: settings) {
                new.isMeteringEnabled = true
                started = new.record()
                if started { recorder = new } else { new.stop(); try? FileManager.default.removeItem(at: url) }
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(started) } }
        }
    }

    /// How long it has run and how loud it is, 0 to 1. Nil once it has stopped by itself.
    public func read(_ done: @escaping @MainActor ((time: TimeInterval, level: Double)?) -> Void) {
        queue.async { [self] in
            var now: (time: TimeInterval, level: Double)?
            if let recorder, recorder.isRecording {
                recorder.updateMeters()
                now = (recorder.currentTime, min(max(Double(recorder.averagePower(forChannel: 0) + 50) / 50, 0), 1))
            }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(now) } }
        }
    }

    /// Done when it returns, so that the file is whole even at quit.
    public func stop() {
        queue.sync {
            recorder?.stop()
            recorder = nil
        }
    }
}
