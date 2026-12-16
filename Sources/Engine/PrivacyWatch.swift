// Whether a microphone or a camera is in use, for the first widget (docs/ENGINE.md stage
// 2e, SPEC 3.2 "Mic & Camera lights"). Both come from the devices' public "running
// somewhere" flags, which any app using a device sets, followed with property listeners
// rather than a poll. Needs no permission: it never opens a device.

import CoreAudio
import CoreMediaIO
import Foundation

public final class PrivacyWatch {
    public struct State: Equatable {
        public var microphone = false
        public var camera = false
        public init(microphone: Bool = false, camera: Bool = false) {
            self.microphone = microphone
            self.camera = camera
        }
    }

    /// Called on the main thread when either changes.
    public var onChange: ((State) -> Void)?
    public private(set) var state = State()
    /// The first read is always reported.
    private var reported = false

    private let queue = DispatchQueue(label: "menubar-fluid.privacy")
    private var audioDevices: [AudioObjectID] = []
    private var cameraDevices: [CMIOObjectID] = []
    private var audioListener: AudioObjectPropertyListenerBlock?
    private var cameraListener: CMIOObjectPropertyListenerBlock?

    public init() {}

    public func start() {
        let audio: AudioObjectPropertyListenerBlock = { [weak self] _, _ in self?.reread() }
        let camera: CMIOObjectPropertyListenerBlock = { [weak self] _, _ in self?.reread() }
        audioListener = audio
        cameraListener = camera
        var list = Self.audioAddress(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, queue, audio)
        var cameras = Self.cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cameras, queue, camera)
        queue.async { self.reread() }
    }

    public func stop() {
        queue.sync {
            var list = Self.audioAddress(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
            if let audioListener {
                AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &list, queue, audioListener)
            }
            var cameras = Self.cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
            if let cameraListener {
                CMIOObjectRemovePropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cameras, queue, cameraListener)
            }
            listen(audio: [], cameras: [])
        }
    }

    // MARK: On the queue

    private func reread() {
        // Not devices joined from others: one that holds a microphone runs it too, and it counts by itself. Ours, which hear
        // what the Mac plays, lit this light with no microphone in use (seen live 2026-12-16).
        let microphones = Self.audioDeviceIDs().filter {
            Self.hasInput($0) && HAL.read($0, kAudioDevicePropertyTransportType, UInt32(0)) != kAudioDeviceTransportTypeAggregate
        }
        let cameras = Self.cameraDeviceIDs()
        listen(audio: microphones, cameras: cameras)
        let next = State(microphone: microphones.contains { Self.audioRunning($0) },
                         camera: cameras.contains { Self.cameraRunning($0) })
        DispatchQueue.main.async {
            guard next != self.state || !self.reported else { return }
            self.reported = true
            self.state = next
            self.onChange?(next)
        }
    }

    /// Listens to each device's flag, so a device plugged in or out re-registers.
    private func listen(audio: [AudioObjectID], cameras: [CMIOObjectID]) {
        if audio != audioDevices, let audioListener {
            for device in audioDevices {
                var address = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
                AudioObjectRemovePropertyListenerBlock(device, &address, queue, audioListener)
            }
            for device in audio {
                var address = Self.audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
                AudioObjectAddPropertyListenerBlock(device, &address, queue, audioListener)
            }
            audioDevices = audio
        }
        if cameras != cameraDevices, let cameraListener {
            for device in cameraDevices {
                var address = Self.cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
                CMIOObjectRemovePropertyListenerBlock(device, &address, queue, cameraListener)
            }
            for device in cameras {
                var address = Self.cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
                CMIOObjectAddPropertyListenerBlock(device, &address, queue, cameraListener)
            }
            cameraDevices = cameras
        }
    }

    // MARK: Core Audio

    private static func audioAddress(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope)
        -> AudioObjectPropertyAddress
    {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func audioDeviceIDs() -> [AudioObjectID] {
        var address = audioAddress(kAudioHardwarePropertyDevices, scope: kAudioObjectPropertyScopeGlobal)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size) == noErr
        else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids) == noErr
        else { return [] }
        return ids
    }

    private static func hasInput(_ device: AudioObjectID) -> Bool {
        var address = audioAddress(kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    private static func audioRunning(_ device: AudioObjectID) -> Bool {
        var address = audioAddress(kAudioDevicePropertyDeviceIsRunningSomewhere, scope: kAudioObjectPropertyScopeGlobal)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr && running != 0
    }

    // MARK: Core Media IO

    private static func cameraAddress(_ selector: CMIOObjectPropertySelector) -> CMIOObjectPropertyAddress {
        CMIOObjectPropertyAddress(mSelector: selector,
                                  mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                                  mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain))
    }

    private static func cameraDeviceIDs() -> [CMIOObjectID] {
        var address = cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        var size: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &size) == 0
        else { return [] }
        var ids = [CMIOObjectID](repeating: 0, count: Int(size) / MemoryLayout<CMIOObjectID>.size)
        var used: UInt32 = 0
        guard CMIOObjectGetPropertyData(CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, size, &used, &ids) == 0
        else { return [] }
        return Array(ids.prefix(Int(used) / MemoryLayout<CMIOObjectID>.size))
    }

    private static func cameraRunning(_ device: CMIOObjectID) -> Bool {
        var address = cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        var running: UInt32 = 0
        var used: UInt32 = 0
        return CMIOObjectGetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &used, &running) == 0
            && running != 0
    }
}
