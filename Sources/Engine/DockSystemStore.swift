// The macOS Dock's hide settings, `autohide` and `autohide-delay` in `com.apple.dock`: read, written, and the Dock
// restarted so that they count (research/022 A). What to write is DockSettings's.

import AppKit
import BarModel

public enum DockSystemStore {
    private static let domain = "com.apple.dock" as CFString

    /// As `com.apple.dock` has them now, read as `DockWatch` reads it.
    public static func read(now: Double) -> DockSystem {
        CFPreferencesAppSynchronize(domain)
        let autohide = CFPreferencesCopyAppValue("autohide" as CFString, domain)
        let delay = CFPreferencesCopyAppValue("autohide-delay" as CFString, domain)
        return DockSystem(autohide: flag(autohide), delay: number(delay), saved: now)
    }

    /// Writes them, then restarts the Dock as `killall Dock` does: it is sent SIGTERM, and launchd starts it again.
    public static func apply(_ writes: [DockWrite]) {
        for write in writes {
            switch write {
            case let .bool(key, value): CFPreferencesSetAppValue(key as CFString, value as CFBoolean, domain)
            case let .number(key, value): CFPreferencesSetAppValue(key as CFString, value as NSNumber, domain)
            case let .remove(key): CFPreferencesSetAppValue(key as CFString, nil, domain)
            }
        }
        CFPreferencesAppSynchronize(domain)
        for dock in docks() { kill(dock, SIGTERM) }
    }

    /// The Dock's processes, from the kernel's list. One launchd has just started is in it before `NSRunningApplication` lists it,
    /// so a write soon after another, as when the switch goes on and off or the app quits at once, still restarts it.
    private static func docks() -> [pid_t] {
        let path = "/System/Library/CoreServices/Dock.app/Contents/MacOS/Dock"
        var pids = [pid_t](repeating: 0, count: 8192)
        let count = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(count, 0)).filter { pid in
            var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN)) // PROC_PIDPATHINFO_MAXSIZE
            return pid > 0 && proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 && String(cString: buffer) == path
        }
    }

    /// `defaults write` without `-bool` leaves a switch as text.
    private static func flag(_ value: CFPropertyList?) -> Bool? {
        if let number = value as? NSNumber { return number.boolValue }
        return (value as? String).flatMap(DockSettings.flag)
    }

    /// `defaults write` can leave a number as text.
    private static func number(_ value: CFPropertyList?) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        return (value as? String).flatMap(Double.init)
    }
}
