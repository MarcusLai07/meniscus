// A key that works whichever app is in front, as the dock's ⌃⌥⌘D (docs/DOCK.md, "Hiding"). Carbon's `RegisterEventHotKey`,
// which takes the key from every other app and needs no permission (research/023 B, HIToolbox's `CarbonEvents.h`).

import BarModel
import Carbon
import Foundation

public final class Hotkey {
    /// What each registered key does, by its number. Carbon's handler can't hold a reference to us.
    private static var actions: [UInt32: () -> Void] = [:]
    private static var handler: EventHandlerRef?
    private static var count: UInt32 = 0

    private let number: UInt32
    private let reference: EventHotKeyRef

    /// Nil when macOS won't take it: when another app holds it exclusively too. Unregistered when it goes. `key` is a virtual key code
    /// (`kVK_…`), `modifiers` Carbon's (`cmdKey | optionKey | controlKey | shiftKey`).
    public init?(key: UInt32, modifiers: UInt32, _ pressed: @escaping () -> Void) {
        guard Self.install() else { return nil }
        Self.count += 1
        var reference: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x4D6E_7363), id: Self.count) // "Mnsc"
        // Exclusive: without it macOS lets several apps hold one key, and all of them hear it. With it, only we do while it is
        // ours, and it is refused if another app holds it exclusively too; one held the ordinary way can't be told (CarbonEvents.h,
        // checked by running: research/023 B).
        guard RegisterEventHotKey(key, modifiers, id, GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference) == noErr,
              let reference else { return nil }
        number = Self.count
        self.reference = reference
        Self.actions[number] = pressed
    }

    deinit {
        UnregisterEventHotKey(reference)
        Self.actions[number] = nil
    }

    /// One handler for every key, on the main thread.
    private static func install() -> Bool {
        if handler != nil { return true }
        var pressed = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            let read = GetEventParameter(
                event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                MemoryLayout<EventHotKeyID>.size, nil, &id
            )
            if read == noErr { Hotkey.actions[id.id]?() }
            return noErr
        }, 1, &pressed, nil, &handler)
        return status == noErr
    }
}

extension Hotkey {
    /// The dock's, from what is stored. Nil when macOS won't take it.
    public convenience init?(_ hotkey: DockHotkey, _ pressed: @escaping () -> Void) {
        let held = MenuShortcut.Modifiers(rawValue: hotkey.modifiers)
        let carbon = [(MenuShortcut.Modifiers.command, cmdKey), (.shift, shiftKey), (.option, optionKey), (.control, controlKey)]
            .filter { held.contains($0.0) }.reduce(0) { $0 | $1.1 }
        self.init(key: UInt32(hotkey.key), modifiers: UInt32(carbon), pressed)
    }
}

/// While a shortcut is recorded: every hotkey off, macOS's and other apps', so that the key reaches our window and not the
/// app that holds it. It needs Accessibility, and holds only while Meniscus is in front: macOS turns them on again when it
/// isn't, or quits (CarbonEvents.h, `PushSymbolicHotKeyMode`). On again when this goes.
public final class HotkeysOff {
    private let token: UnsafeMutableRawPointer?

    public init() { token = PushSymbolicHotKeyMode(OptionBits(kHIHotKeyModeAllDisabled)) }

    deinit { if let token { PopSymbolicHotKeyMode(token) } }
}
