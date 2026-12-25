import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import os

nonisolated enum SelfTest {
    static func run() -> Int32 {
        var failures: [String] = []
        var checks = 0

        func expect(_ condition: Bool, _ message: String) {
            checks += 1
            if !condition {
                failures.append(message)
            }
        }

        expect(CleanDuration.allCases.map(\.seconds) == [30, 60, 120, 300], "durations drifted")
        expect(CleanDuration.allCases.allSatisfy { (1 ... 300).contains($0.seconds) }, "duration out of range")
        expect(Timing.armingSeconds == 3, "arming delay drifted")
        expect(Timing.hardStopGraceSeconds == 2, "hard stop grace drifted")
        expect(Timing.clock(0) == "0:00", "clock 0")
        expect(Timing.clock(30) == "0:30", "clock 30")
        expect(Timing.clock(60) == "1:00", "clock 60")
        expect(Timing.clock(300) == "5:00", "clock 300")
        expect(Timing.clock(61) == "1:01", "clock 61")
        expect(Timing.clock(-4) == "0:00", "clock negative")

        for type in [CGEventType.keyDown, .keyUp, .flagsChanged] {
            expect(
                EventPolicy.decide(typeRaw: type.rawValue) == .drop,
                "key event \(type.rawValue) was not dropped"
            )
        }
        expect(EventPolicy.decide(typeRaw: EventPolicy.systemDefinedRaw) == .drop, "media keys were not dropped")
        expect(
            EventPolicy.decide(typeRaw: EventPolicy.systemDefinedRaw, subtype: 8) == .drop,
            "media controls were not dropped"
        )
        for subtype in [1, 7, 10, 11, 12, 13] {
            expect(
                EventPolicy.decide(typeRaw: EventPolicy.systemDefinedRaw, subtype: Int64(subtype)) == .passThrough,
                "system subtype \(subtype) was swallowed"
            )
        }
        expect(systemTapKeeps(subtype: 8) == false, "media control passed through the tap callback")
        for subtype in [1, 7, 10, 11, 12, 13] {
            expect(
                systemTapKeeps(subtype: Int64(subtype)),
                "system subtype \(subtype) was dropped by the tap callback"
            )
        }
        expect(
            EventPolicy.decide(typeRaw: CGEventType.keyDown.rawValue, subtype: 1) == .drop,
            "a key was passed because of a power subtype"
        )
        expect(
            TapPort.locations == [.cgSessionEventTap, .cgAnnotatedSessionEventTap],
            "the lock no longer watches both tap locations"
        )
        expect(
            EventPolicy.decide(typeRaw: CGEventType.tapDisabledByTimeout.rawValue) == .reenableTap,
            "timeout did not reenable"
        )
        expect(
            EventPolicy.decide(typeRaw: CGEventType.tapDisabledByUserInput.rawValue) == .reenableTap,
            "user-input disable did not reenable"
        )

        let pointerTypes: [CGEventType] = [
            .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
            .mouseMoved, .leftMouseDragged, .rightMouseDragged,
            .scrollWheel, .otherMouseDown, .otherMouseUp, .otherMouseDragged,
            .tabletPointer, .tabletProximity,
        ]
        for type in pointerTypes {
            expect(
                EventPolicy.decide(typeRaw: type.rawValue) == .passThrough,
                "pointer event \(type.rawValue) was swallowed"
            )
        }
        for raw: UInt32 in [18, 19, 20, 29, 30, 31, 32, 34] {
            expect(EventPolicy.decide(typeRaw: raw) == .passThrough, "gesture \(raw) was swallowed")
        }

        let maskBits = Set((0 ..< 64).compactMap { shift -> UInt32? in
            let bit = CGEventMask(1) << CGEventMask(shift)
            return EventPolicy.mask & bit == 0 ? nil : UInt32(shift)
        })
        expect(maskBits == Set(EventPolicy.blockedTypes), "mask bits \(maskBits) != blocked types")

        expect(
            OwnerGate.allows(user: "ankan-macbook", home: "/Users/ankan-macbook", uid: 501, euid: 501),
            "owner rejected"
        )
        expect(
            OwnerGate.allows(user: "ankan-macbook", home: "/Users/ankan-macbook/", uid: 501, euid: 501),
            "trailing slash rejected"
        )
        expect(
            OwnerGate.allows(
                user: "ankan-macbook",
                home: "/Users/ankan-macbook/../ankan-macbook",
                uid: 501,
                euid: 501
            ),
            "normalized home rejected"
        )
        expect(
            !OwnerGate.allows(user: "someone", home: "/Users/ankan-macbook", uid: 501, euid: 501),
            "other user accepted"
        )
        expect(
            !OwnerGate.allows(user: "ankan-macbook", home: "/Users/someone", uid: 501, euid: 501),
            "other home accepted"
        )
        expect(
            !OwnerGate.allows(user: "root", home: "/var/root", uid: 0, euid: 0),
            "root accepted"
        )
        expect(
            !OwnerGate.allows(user: "ankan-macbook", home: "/Users/ankan-macbook", uid: 501, euid: 0),
            "mismatched euid accepted"
        )
        expect(
            !OwnerGate.allows(user: "", home: "/Users/ankan-macbook", uid: 501, euid: 501),
            "empty user accepted"
        )
        let thisLogin = NSUserName().caseInsensitiveCompare(OwnerGate.allowedUser) == .orderedSame
            && OwnerGate.standardize(NSHomeDirectory()).caseInsensitiveCompare(OwnerGate.allowedHome) == .orderedSame
        expect(
            OwnerGate.currentAllows() == thisLogin,
            "this login was \(OwnerGate.currentAllows() ? "accepted" : "rejected") (user \(NSUserName()) home \(NSHomeDirectory()) uid \(getuid()))"
        )
        expect(
            OwnerGate.allows(user: "Ankan-MacBook", home: "/Users/ANKAN-MACBOOK", uid: 501, euid: 501),
            "same account with different case rejected"
        )
        expect(
            OwnerGate.allows(user: "ankan-macbook", home: "/Users/ankan-macbook/./", uid: 501, euid: 501),
            "dot home rejected"
        )
        expect(
            OwnerGate.allows(user: "ankan-macbook", home: "/tmp/../Users/ankan-macbook", uid: 501, euid: 501),
            "parent-normalized home rejected"
        )
        expect(
            !OwnerGate.allows(user: "ankan-macbook", home: "/Users/ankan-macbook/Desktop", uid: 501, euid: 501),
            "home subdirectory accepted"
        )
        expect(
            !OwnerGate.allows(user: "ankan-macbook", home: "", uid: 501, euid: 501),
            "empty home accepted"
        )
        expect(
            !OwnerGate.allows(user: "ankan-macbook ", home: "/Users/ankan-macbook", uid: 501, euid: 501),
            "padded user accepted"
        )
        expect(
            !OwnerGate.allows(
                user: "ankan-macbook",
                home: "/Users/ankan-macbook/../ankan-macbook/Public",
                uid: 501,
                euid: 501
            ),
            "home plus extra folder accepted"
        )

        checkSession(expect: expect)
        checkKillClaim(expect: expect)

        if failures.isEmpty {
            print("Keyboard Cleaner self-test: PASS (\(checks) checks)")
            return 0
        }
        for failure in failures {
            print("FAIL: \(failure)")
        }
        print("Keyboard Cleaner self-test: FAIL (\(failures.count) of \(checks))")
        return 1
    }

    private static func checkSession(expect: (Bool, String) -> Void) {
        let start = Date(timeIntervalSinceReferenceDate: 10_000)
        var session = CleaningSession()

        expect(
            session.lockTapped(now: start, duration: .oneMinute, trusted: false) == .needPermission,
            "untrusted lock did not ask for permission"
        )
        expect(session.phase == .ready, "untrusted lock left ready")

        expect(
            session.lockTapped(now: start, duration: .thirty, trusted: true) == .beginArming(.thirty),
            "trusted lock did not arm"
        )
        let fireAt = start.addingTimeInterval(TimeInterval(Timing.armingSeconds))
        expect(
            session.phase == .arming(fireAt: fireAt, duration: .thirty),
            "arming window was not 3 seconds"
        )
        expect(
            session.lockTapped(now: start, duration: .fiveMinutes, trusted: true) == .none,
            "a second lock changed the arming choice"
        )
        expect(
            session.phase == .arming(fireAt: fireAt, duration: .thirty),
            "arming duration changed after a second click"
        )

        let almost = fireAt.addingTimeInterval(-0.000_000_001)
        expect(session.tick(now: almost, tapEnabled: false) == .none, "locked early")
        expect(session.phase == .arming(fireAt: fireAt, duration: .thirty), "left arming early")
        expect(
            session.tick(now: fireAt, tapEnabled: false) == .installTap(.thirty),
            "did not ask to install at the arming boundary"
        )
        expect(session.phase == .arming(fireAt: fireAt, duration: .thirty), "install moved the phase early")
        expect(
            session.tick(now: fireAt.addingTimeInterval(1), tapEnabled: true) == .installTap(.thirty),
            "a missed install was not asked again"
        )

        expect(session.cancel() == .release(.cancelledArming), "cancel did not leave arming")
        expect(session.phase == .ready, "cancel did not return to ready")
        expect(session.cancel() == .none, "cancel from ready did something")
        expect(
            session.tick(now: fireAt.addingTimeInterval(30), tapEnabled: true) == .none,
            "a cancelled arming still installed"
        )

        expect(
            session.lockTapped(now: start, duration: .oneMinute, trusted: true) == .beginArming(.oneMinute),
            "could not arm again"
        )
        expect(session.tapInstallFailed() == .installFailed, "failed install did not return to ready")
        expect(session.phase == .ready, "failed install stayed arming")
        expect(session.tapInstallFailed() == .none, "failed install ran twice")
        expect(
            session.tick(now: start.addingTimeInterval(30), tapEnabled: true) == .none,
            "a failed install still locked"
        )

        for duration in CleanDuration.allCases {
            var run = CleaningSession()
            let click = Date(timeIntervalSinceReferenceDate: 50_000)
            expect(
                run.lockTapped(now: click, duration: duration, trusted: true) == .beginArming(duration),
                "\(duration.seconds)s did not arm"
            )
            let fire = click.addingTimeInterval(3)
            expect(run.tick(now: fire, tapEnabled: true) == .installTap(duration), "\(duration.seconds)s did not install")
            let lockedAt = fire.addingTimeInterval(0.4)
            expect(run.tapInstalled(now: lockedAt) == .none, "\(duration.seconds)s install was not accepted")
            let deadline = lockedAt.addingTimeInterval(TimeInterval(duration.seconds))
            expect(
                run.phase == .locked(deadline: deadline, duration: duration, failedChecks: 0),
                "\(duration.seconds)s deadline was not the full timer"
            )
            expect(run.tapInstalled(now: lockedAt.addingTimeInterval(50)) == .none, "second install moved the deadline")
            expect(
                run.phase == .locked(deadline: deadline, duration: duration, failedChecks: 0),
                "second install changed the lock"
            )
            let beforeEnd = deadline.addingTimeInterval(-0.001)
            expect(run.tick(now: beforeEnd, tapEnabled: true) == .none, "\(duration.seconds)s ended early")
            expect(
                run.tick(now: deadline, tapEnabled: false) == .release(.timer),
                "\(duration.seconds)s did not end on the deadline, or a dead tap won"
            )
            expect(run.phase == .ready, "\(duration.seconds)s stayed locked")
            expect(run.tick(now: deadline.addingTimeInterval(5), tapEnabled: false) == .none, "timer released twice")
        }

        var locked = CleaningSession()
        let origin = Date(timeIntervalSinceReferenceDate: 80_000)
        _ = locked.lockTapped(now: origin, duration: .twoMinutes, trusted: true)
        let lockedAt = origin.addingTimeInterval(3)
        _ = locked.tick(now: lockedAt, tapEnabled: true)
        _ = locked.tapInstalled(now: lockedAt)
        let mid = lockedAt.addingTimeInterval(10)
        expect(locked.tick(now: mid, tapEnabled: false) == .none, "first missed tap check ended the wipe")
        expect(locked.tick(now: mid, tapEnabled: false) == .none, "second missed tap check ended the wipe")
        expect(locked.tick(now: mid, tapEnabled: true) == .none, "a recovered tap did not keep the wipe")
        expect(locked.tick(now: mid, tapEnabled: false) == .none, "count did not reset after the tap returned")
        expect(locked.tick(now: mid, tapEnabled: false) == .none, "second miss after recovery ended the wipe")
        expect(locked.tick(now: mid, tapEnabled: false) == .release(.tapLost), "third missed tap check kept the wipe")
        expect(locked.phase == .ready, "a lost tap stayed locked")
        expect(locked.unlock() == .none, "unlock after the tap was lost did extra work")

        var quitting = CleaningSession()
        _ = quitting.lockTapped(now: origin, duration: .oneMinute, trusted: true)
        expect(quitting.unlock() == .release(.cancelledArming), "unlock during the pause did not cancel")
        expect(quitting.phase == .ready, "unlock during the pause stayed arming")
        _ = quitting.lockTapped(now: origin, duration: .oneMinute, trusted: true)
        _ = quitting.tick(now: lockedAt, tapEnabled: true)
        _ = quitting.tapInstalled(now: lockedAt)
        let held = quitting.phase
        expect(quitting.cancel() == .none, "cancel unlocked a running wipe")
        expect(quitting.phase == held, "cancel changed a running wipe")
        expect(quitting.lockTapped(now: mid, duration: .fiveMinutes, trusted: true) == .none, "lock during a wipe restarted it")
        expect(quitting.quit() == .release(.quit), "quit did not restore the keyboard")
        expect(quitting.phase == .ready, "quit stayed locked")
        expect(quitting.quit() == .none, "quit ran twice")
        expect(quitting.unlock() == .none, "unlock from ready did something")
    }

    private static func checkKillClaim(expect: (Bool, String) -> Void) {
        let claim = KillClaim()
        let wins = OSAllocatedUnfairLock(initialState: 0)
        DispatchQueue.concurrentPerform(iterations: 64) { _ in
            if claim.take() {
                wins.withLock { $0 += 1 }
            }
        }
        expect(wins.withLock { $0 } == 1, "one of 64 racers must win the hard stop, got \(wins.withLock { $0 })")
        expect(claim.take() == false, "a spent hard stop fired again")

        let fresh = KillClaim()
        expect(fresh.take(), "first hard stop claim lost")
        expect(!fresh.take(), "second hard stop claim won")
    }

    /// Builds the same system-defined event AppKit does, then runs the tap callback.
    private static func systemTapKeeps(subtype: Int64) -> Bool {
        guard let appEvent = NSEvent.otherEvent(
            with: .systemDefined,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            subtype: Int16(subtype),
            data1: 0,
            data2: 0
        ), let event = appEvent.cgEvent,
          let type = CGEventType(rawValue: EventPolicy.systemDefinedRaw),
          let proxy = OpaquePointer(bitPattern: 1)
        else { return false }
        return TapCallback.function(proxy, type, event, nil) != nil
    }
}

#if KC_DEV_TOOLS
nonisolated enum TapFire {
    /// Posts one harmless F18 key (no character) through a live tap, then removes the tap.
    static func run() -> Int32 {
        guard TapPort.shared.install() else {
            print("tap-fire: not-created")
            return 2
        }
        defer { TapPort.shared.remove() }
        guard let source = CGEventSource(stateID: .hidSystemState),
              let down = CGEvent(keyboardEventSource: source, virtualKey: 79, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 79, keyDown: false)
        else {
            print("tap-fire: could not build the test event")
            return 1
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        CFRunLoopRunInMode(.defaultMode, 0.25, false)
        let drops = TapStats.dropCount()
        print("tap-fire: drops=\(drops)")
        return drops >= 1 ? 0 : 1
    }
}
#endif

nonisolated enum TapProbe {
    static func run() -> Int32 {
        let trusted = AXIsProcessTrusted()
        let listen = CGPreflightListenEventAccess()
        if TapPort.probe() {
            print("tap-probe: created trusted=\(trusted) listen=\(listen)")
            return 0
        }
        print("tap-probe: not-created trusted=\(trusted) listen=\(listen)")
        return 2
    }
}
