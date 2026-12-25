import CoreGraphics
import Foundation
import Synchronization
import os

nonisolated enum Log {
    static let session = Logger(subsystem: "com.ankan.keyboardcleaner", category: "session")
}

/// C callback for the session event tap. It never reads the key code.
nonisolated enum TapStats {
    static let record = CommandLine.arguments.contains("--tap-fire")
        || CommandLine.arguments.contains("--edge-live")
    private static let drops = OSAllocatedUnfairLock(initialState: 0)

    static func reset() {
        drops.withLock { $0 = 0 }
    }

    static func noteDrop() {
        guard record else { return }
        drops.withLock { $0 += 1 }
    }

    static func dropCount() -> Int {
        drops.withLock { $0 }
    }
}

nonisolated enum TapCallback {
    static let function: CGEventTapCallBack = { _, type, event, _ in
        let subtype = type.rawValue == EventPolicy.systemDefinedRaw
            ? event.getIntegerValueField(EventPolicy.systemSubtypeField)
            : 0
        switch EventPolicy.decide(typeRaw: type.rawValue, subtype: subtype) {
        case .drop:
            TapStats.noteDrop()
            return nil
        case .passThrough:
            return Unmanaged.passUnretained(event)
        case .reenableTap:
            // macOS turns a tap off if the callback is slow or a secure-input field
            // (a password box) takes over. Turn it back on, or the lock ends early
            // and the next wipe types into whatever is in front.
            TapPort.shared.reenable()
            Log.session.notice("event tap was disabled by the system and turned back on")
            return Unmanaged.passUnretained(event)
        }
    }
}

/// Session taps for this login. A post further downstream is caught by the
/// annotated tap. Both are removed before a normal quit.
nonisolated final class TapPort: Sendable {
    static let shared = TapPort()
    static let locations: [CGEventTapLocation] = [
        .cgSessionEventTap,
        .cgAnnotatedSessionEventTap,
    ]

    private struct Slot: @unchecked Sendable {
        let ports: [CFMachPort]
        let sources: [CFRunLoopSource]
    }

    private let state = Mutex<Slot?>(nil)

    private init() {}

    /// Creates a tap and leaves it disabled, without adding it to a run loop.
    /// Used only to ask macOS whether this app is allowed to filter events.
    static func probe() -> Bool {
        guard let port = makePort(at: .cgSessionEventTap) else { return false }
        CGEvent.tapEnable(tap: port, enable: false)
        return true
    }

    func install() -> Bool {
        precondition(Thread.isMainThread, "the tap has to live on the main run loop")
        if state.withLock({ $0 != nil }) {
            return isEnabled()
        }
        var ports: [CFMachPort] = []
        var sources: [CFRunLoopSource] = []
        for location in Self.locations {
            guard let port = Self.makePort(at: location),
                  let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
            else {
                for port in ports {
                    CGEvent.tapEnable(tap: port, enable: false)
                }
                return false
            }
            ports.append(port)
            sources.append(source)
        }

        state.withLock { existing in
            existing = Slot(ports: ports, sources: sources)
        }
        for source in sources {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
        for port in ports {
            CGEvent.tapEnable(tap: port, enable: true)
        }
        // A tap that did not turn on must not stay installed. Otherwise keys
        // would be blocked with no timer and no Unlock button.
        if ports.allSatisfy({ CGEvent.tapIsEnabled(tap: $0) }) {
            return true
        }
        remove()
        return false
    }

    func remove() {
        precondition(Thread.isMainThread, "the tap has to be removed on the main run loop")
        let slot: Slot? = state.withLock { existing in
            let current = existing
            existing = nil
            return current
        }
        guard let slot else { return }
        for port in slot.ports {
            CGEvent.tapEnable(tap: port, enable: false)
        }
        for source in slot.sources {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    func reenable() {
        state.withLock { slot in
            guard let slot else { return }
            for port in slot.ports {
                CGEvent.tapEnable(tap: port, enable: true)
            }
        }
    }

    func isEnabled() -> Bool {
        state.withLock { slot in
            guard let slot else { return false }
            return slot.ports.allSatisfy { CGEvent.tapIsEnabled(tap: $0) }
        }
    }

    private static func makePort(at location: CGEventTapLocation) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: location,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: EventPolicy.mask,
            callback: TapCallback.function,
            userInfo: nil
        )
    }
}

/// Best-effort release of Shift, Control, Option, Command, and Fn after the tap is gone.
/// Caps Lock is left alone so this cannot toggle it.
nonisolated enum ModifierReset {
    static let keyCodes: [CGKeyCode] = [54, 55, 56, 58, 59, 60, 61, 62, 63]

    static func postClear() {
        guard let source = CGEventSource(stateID: .hidSystemState) else { return }
        for code in keyCodes {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else {
                continue
            }
            event.type = .flagsChanged
            event.flags = []
            event.setIntegerValueField(.keyboardEventKeycode, value: Int64(code))
            event.post(tap: .cgAnnotatedSessionEventTap)
        }
    }
}

/// Last-resort exit if the interface stops running after a lock has started.
nonisolated final class HardStop: Sendable {
    private let claim = KillClaim()
    private let source: DispatchSourceTimer

    init(after seconds: Int) {
        let source = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        self.source = source
        source.schedule(deadline: .now() + .seconds(seconds), leeway: .milliseconds(200))
        let claim = self.claim
        source.setEventHandler {
            if claim.take() {
                _exit(0)
            }
        }
        source.resume()
    }

    func cancel() {
        _ = claim.take()
        source.cancel()
    }
}
