// Core Audio's objects and their properties, as the equalizer and the Visualizer use them.

import CoreAudio

enum HAL {
    static let system = AudioObjectID(kAudioObjectSystemObject), none = AudioObjectID(kAudioObjectUnknown)

    static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func read<Value>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector, _ fallback: Value) -> Value {
        var address = address(selector), size = UInt32(MemoryLayout<Value>.size)
        let room = UnsafeMutablePointer<Value>.allocate(capacity: 1)
        room.initialize(to: fallback)
        defer { room.deinitialize(count: 1); room.deallocate() }
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, room) == noErr ? room.pointee : fallback
    }

    /// The speakers or headphones in use.
    static var output: AudioObjectID { read(system, kAudioHardwarePropertyDefaultOutputDevice, none) }

    /// Everything that has to do with sound at the moment, whether it plays or not.
    static func processes() -> [AudioObjectID] {
        var address = address(kAudioHardwarePropertyProcessObjectList), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var all = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &all) == noErr else { return [] }
        return Array(all.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
    }

    /// A tap and the device it is read from. With the output in that device too, both run on the same clock and
    /// what was heard can be played. macOS asks the person in here, the first time, and nothing goes on until
    /// they answer.
    static func join(_ description: CATapDescription, name: String, withOutput: Bool = true) -> (tap: AudioObjectID, device: AudioObjectID)? {
        let output = withOutput ? read(output, kAudioDevicePropertyDeviceUID, "" as CFString) as String : nil
        var tap = none, device = none
        guard output != "", AudioHardwareCreateProcessTap(description, &tap) == noErr else { return nil }
        var parts: [String: Any] = [
            kAudioAggregateDeviceNameKey: name, kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true, kAudioAggregateDeviceIsStackedKey: false, kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: description.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        if let output {
            parts[kAudioAggregateDeviceMainSubDeviceKey] = output
            parts[kAudioAggregateDeviceSubDeviceListKey] = [[kAudioSubDeviceUIDKey: output]]
        }
        guard AudioHardwareCreateAggregateDevice(parts as CFDictionary, &device) == noErr else {
            AudioHardwareDestroyProcessTap(tap)
            return nil
        }
        return (tap, device)
    }
}
