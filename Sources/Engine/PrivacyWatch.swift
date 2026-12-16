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
    private let microphones = HAL.Runs()
    /// The cameras followed so far: once and for good, as in `HAL.Runs`.
    private var cameras: Set<CMIOObjectID> = []

    public init() {}

    public func start() {
        var list = HAL.address(kAudioHardwarePropertyDevices)
        AudioObjectAddPropertyListenerBlock(HAL.system, &list, queue) { [weak self] _, _ in self?.reread() }
        var cameras = Self.cameraAddress(CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices))
        CMIOObjectAddPropertyListenerBlock(CMIOObjectID(kCMIOObjectSystemObject), &cameras, queue) { [weak self] _, _ in self?.reread() }
        queue.async { self.reread() }
    }

    // MARK: On the queue

    private func reread() {
        // Not devices joined from others: one that holds a microphone runs it too, and it counts by itself. Ours, which hear
        // what the Mac plays, lit this light with no microphone in use (seen live 2026-12-16).
        let microphones = HAL.devices().filter {
            Self.hasInput($0) && HAL.read($0, kAudioDevicePropertyTransportType, UInt32(0)) != kAudioDeviceTransportTypeAggregate
        }
        let cameras = Self.cameraDeviceIDs()
        self.microphones.follow(microphones, on: queue) { [weak self] in self?.reread() }
        self.cameras.formIntersection(cameras)
        var address = Self.cameraAddress(CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere))
        for camera in cameras where self.cameras.insert(camera).inserted {
            CMIOObjectAddPropertyListenerBlock(camera, &address, queue) { [weak self] _, _ in self?.reread() }
        }
        let next = State(microphone: microphones.contains { HAL.read($0, kAudioDevicePropertyDeviceIsRunningSomewhere, UInt32(0)) != 0 },
                         camera: cameras.contains { Self.cameraRunning($0) })
        DispatchQueue.main.async {
            guard next != self.state || !self.reported else { return }
            self.reported = true
            self.state = next
            self.onChange?(next)
        }
    }

    // MARK: Core Audio

    private static func hasInput(_ device: AudioObjectID) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams, mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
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
