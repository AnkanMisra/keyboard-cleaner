import CoreGraphics
import Darwin
import Foundation

/// Closed set of cleaning timers. There is no longer choice: a cloth cannot
/// extend the lock, and the keyboard always comes back.
nonisolated enum CleanDuration: Int, CaseIterable {
    case thirty = 30
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300

    var seconds: Int { rawValue }

    var title: String {
        switch self {
        case .thirty: "30 s"
        case .oneMinute: "1 min"
        case .twoMinutes: "2 min"
        case .fiveMinutes: "5 min"
        }
    }
}

nonisolated enum Timing {
    /// Hands-off pause so the click that starts the lock, and any held key, is finished
    /// before keystrokes start being dropped.
    static let armingSeconds = 3
    /// If the main thread hangs after the lock starts, the process exits and the
    /// system removes the event tap with it.
    static let hardStopGraceSeconds = 2
    static let tick: TimeInterval = 0.1

    static func clock(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

/// What the event tap does with one event. The callback is not allowed to look at
/// which key it was. A wipe can hit any combination, including a would-be unlock chord.
nonisolated enum EventPolicy {
    enum Decision: Equatable {
        case drop
        case passThrough
        case reenableTap
    }

    /// NX_SYSDEFINED. Brightness, volume, and the rest of the F-row arrive as this
    /// type, not as keyDown.
    static let systemDefinedRaw: UInt32 = 14

    /// NX_SYSDEFINED subtype. `mouseEventSubtype` stays 0 for these events.
    /// Field 83 is the same slot.
    static let systemSubtypeField = CGEventField.scrollWheelEventScrollPhase

    static let blockedTypes: [UInt32] = [
        CGEventType.keyDown.rawValue,
        CGEventType.keyUp.rawValue,
        CGEventType.flagsChanged.rawValue,
        systemDefinedRaw,
    ]

    static var mask: CGEventMask {
        blockedTypes.reduce(0) { partial, type in
            partial | bit(type)
        }
    }

    static func bit(_ type: UInt32) -> CGEventMask {
        CGEventMask(1) << CGEventMask(type)
    }

    static func decide(typeRaw: UInt32, subtype: Int64 = 0) -> Decision {
        switch kcDecide(typeRaw, subtype) {
        case 0: .drop
        case 2: .reenableTap
        default: .passThrough
        }
    }
}

@_silgen_name("kc_decide")
nonisolated func kcDecide(_ typeRaw: UInt32, _ subtype: Int64) -> Int32

/// This copy runs only for one local account. The check happens before any tap exists.
nonisolated enum OwnerGate {
    static let allowedUser = "ankan-macbook"
    static let allowedHome = "/Users/ankan-macbook"

    static func standardize(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    static func allows(user: String, home: String, uid: uid_t, euid: uid_t) -> Bool {
        guard !user.isEmpty, uid != 0, uid == euid else { return false }
        guard user.caseInsensitiveCompare(allowedUser) == .orderedSame else { return false }
        let homePath = standardize(home)
        return homePath.caseInsensitiveCompare(allowedHome) == .orderedSame
    }

    static func currentAllows() -> Bool {
        allows(
            user: NSUserName(),
            home: NSHomeDirectory(),
            uid: getuid(),
            euid: geteuid()
        )
    }
}
