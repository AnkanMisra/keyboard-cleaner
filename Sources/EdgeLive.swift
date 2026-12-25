#if KC_DEV_TOOLS
import CoreGraphics
import Foundation
import os

/// Proves a live filter hides keys from a tap behind it, then lets the same keys through
/// after the filter is removed. Uses F18 only, so a miss cannot open Launchpad.
/// The filter is installed for about two seconds. The pointer is never posted.
nonisolated enum EdgeLive {
    private static let f18: CGKeyCode = 79
    private static let shift: CGKeyCode = 56

    static func run() -> Int32 {
        print("edge-live: blocking keys for about 2 seconds")
        fflush(stdout)
        let witness = EventWitness()
        defer {
            TapPort.shared.remove()
            witness.stop()
        }
        guard witness.start() else {
            print("edge-live: listener-not-created")
            return 2
        }

        var failures: [String] = []
        _ = postSequence()
        witness.spinUntilSettled(timeout: 0.3) { $0.keyDown >= 1 }
        let baseline = witness.snapshot()
        if baseline.keyDown < 1 {
            failures.append("baseline F18 was not seen downstream (keyboard path is not delivering keys)")
            report(failures: failures, baseline: baseline, drops: 0, leaked: baseline, restored: baseline, cycles: 0, stable: "0/0", secondDrops: 0, enabledAtEnd: false)
            return 1
        }

        guard TapPort.shared.install() else {
            print("edge-live: filter-not-created")
            return 2
        }
        var blocked: TimeInterval = 0
        let blockedMark = Date()
        var enabledOn = 0
        for _ in 0 ..< 5 {
            witness.spin(0.08)
            if TapPort.shared.isEnabled() {
                enabledOn += 1
            }
        }
        if enabledOn != 5 {
            failures.append("tap enable flickered \(enabledOn)/5 during 0.4s")
        }

        TapStats.reset()
        let duringStart = witness.snapshot()
        let posted = postSequence()
        witness.spinUntil(timeout: 0.25) { TapStats.dropCount() >= max(1, baseline.delivered) }
        let drops = TapStats.dropCount()
        let leaked = witness.snapshot().minus(duringStart)
        if drops < baseline.delivered {
            failures.append("filter dropped \(drops), wanted at least \(baseline.delivered) (posted \(posted))")
        }
        if leaked.delivered != 0 {
            failures.append("keys reached a tap behind the filter: \(leaked.line)")
        }
        blocked += Date().timeIntervalSince(blockedMark)

        TapPort.shared.remove()
        let restoreStart = witness.snapshot()
        _ = postSequence()
        witness.spinUntilSettled(timeout: 0.3) { snap in
            snap.keyDown >= restoreStart.keyDown + baseline.keyDown
                && snap.keyUp >= restoreStart.keyUp + baseline.keyUp
                && snap.flagsChanged >= restoreStart.flagsChanged + baseline.flagsChanged
        }
        let restored = witness.snapshot().minus(restoreStart)
        if restored.keyDown < baseline.keyDown || restored.keyUp < baseline.keyUp || restored.flagsChanged < baseline.flagsChanged {
            failures.append("keys did not all return after the filter was removed")
        }

        var cycles = 0
        for index in 0 ..< 25 {
            TapStats.reset()
            guard TapPort.shared.install() else {
                failures.append("cycle \(index) did not install")
                break
            }
            let cycleMark = Date()
            let cycleStart = witness.snapshot()
            _ = postKey(code: f18, down: true, repeatKey: false, flagsChange: false)
            witness.spinUntil(timeout: 0.15) { TapStats.dropCount() >= 1 }
            let cycleDrops = TapStats.dropCount()
            let cycleLeak = witness.snapshot().keyDown - cycleStart.keyDown
            blocked += Date().timeIntervalSince(cycleMark)
            TapPort.shared.remove()
            if cycleDrops >= 1, cycleLeak == 0 {
                cycles += 1
            } else {
                failures.append("cycle \(index) drops=\(cycleDrops) leaked=\(cycleLeak)")
            }
        }

        TapStats.reset()
        let secondInstalled = TapPort.shared.install()
        let stillInstalled = TapPort.shared.install()
        let secondMark = Date()
        let secondStart = witness.snapshot()
        _ = postKey(code: f18, down: true, repeatKey: false, flagsChange: false)
        witness.spinUntil(timeout: 0.2) { TapStats.dropCount() >= 1 }
        let secondDrops = TapStats.dropCount()
        let secondLeak = witness.snapshot().keyDown - secondStart.keyDown
        blocked += Date().timeIntervalSince(secondMark)
        TapPort.shared.remove()
        TapPort.shared.remove()
        if !secondInstalled || !stillInstalled {
            failures.append("second install while a tap existed returned false")
        }
        if secondDrops < 1 || secondLeak != 0 {
            failures.append("second install drops=\(secondDrops) leaked=\(secondLeak)")
        }

        let finalStart = witness.snapshot()
        _ = postKey(code: f18, down: true, repeatKey: false, flagsChange: false)
        _ = postKey(code: f18, down: false, repeatKey: false, flagsChange: false)
        witness.spinUntilSettled(timeout: 0.3) { snap in
            snap.keyDown > finalStart.keyDown && snap.keyUp > finalStart.keyUp
        }
        let finalDelta = witness.snapshot().minus(finalStart)
        if finalDelta.keyDown < 1 || finalDelta.keyUp < 1 {
            failures.append("keys stayed hidden after the last remove (\(finalDelta.line))")
        }
        let enabledAtEnd = TapPort.shared.isEnabled()
        if enabledAtEnd {
            failures.append("tap still enabled after remove")
        }

        report(
            failures: failures,
            baseline: baseline,
            drops: drops,
            leaked: leaked,
            restored: restored,
            cycles: cycles,
            stable: "\(enabledOn)/5",
            secondDrops: secondDrops,
            enabledAtEnd: enabledAtEnd,
            blockedSeconds: blocked
        )
        return failures.isEmpty ? 0 : 1
    }

    private static func report(
        failures: [String],
        baseline: EventWitness.Snapshot,
        drops: Int,
        leaked: EventWitness.Snapshot,
        restored: EventWitness.Snapshot,
        cycles: Int,
        stable: String,
        secondDrops: Int,
        enabledAtEnd: Bool,
        blockedSeconds: TimeInterval = 0
    ) {
        let summary = "baseline=\(baseline.line) burstDrops=\(drops) downstreamWhileLocked=\(leaked.line) restored=\(restored.line) cycles=\(cycles)/25 stable=\(stable) secondInstallDrops=\(secondDrops) enabledAtEnd=\(enabledAtEnd) blocked=\(String(format: "%.2f", blockedSeconds))s"
        if failures.isEmpty {
            print("edge-live: PASS \(summary)")
        } else {
            for failure in failures {
                print("edge-live FAIL: \(failure)")
            }
            print("edge-live: FAIL \(summary)")
        }
        fflush(stdout)
    }

    @discardableResult
    private static func postSequence() -> Int {
        var posted = 0
        if postKey(code: f18, down: true, repeatKey: false, flagsChange: false) { posted += 1 }
        if postKey(code: f18, down: false, repeatKey: false, flagsChange: false) { posted += 1 }
        if postKey(code: f18, down: true, repeatKey: true, flagsChange: false) { posted += 1 }
        if postKey(code: f18, down: false, repeatKey: false, flagsChange: false) { posted += 1 }
        if postKey(code: shift, down: false, repeatKey: false, flagsChange: true) { posted += 1 }
        return posted
    }

    private static func postKey(code: CGKeyCode, down: Bool, repeatKey: Bool, flagsChange: Bool) -> Bool {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
        else { return false }
        if flagsChange {
            event.type = .flagsChanged
            event.flags = []
        }
        if repeatKey {
            event.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        }
        event.post(tap: .cghidEventTap)
        return true
    }
}

nonisolated final class EventWitness {
    struct Snapshot: Equatable {
        var keyDown = 0
        var keyUp = 0
        var flagsChanged = 0
        var other = 0

        var delivered: Int { keyDown + keyUp + flagsChanged + other }

        var line: String { "down=\(keyDown) up=\(keyUp) flags=\(flagsChanged) other=\(other)" }

        func minus(_ earlier: Snapshot) -> Snapshot {
            Snapshot(
                keyDown: keyDown - earlier.keyDown,
                keyUp: keyUp - earlier.keyUp,
                flagsChanged: flagsChanged - earlier.flagsChanged,
                other: other - earlier.other
            )
        }
    }

    private let counts = OSAllocatedUnfairLock(initialState: Snapshot())
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        if let userInfo {
            let witness = Unmanaged<EventWitness>.fromOpaque(userInfo).takeUnretainedValue()
            witness.note(type.rawValue)
        }
        return Unmanaged.passUnretained(event)
    }

    func start() -> Bool {
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .tailAppendEventTap,
            options: .listenOnly,
            eventsOfInterest: EventPolicy.mask,
            callback: Self.callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ), let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            return false
        }
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return CGEvent.tapIsEnabled(tap: port)
    }

    func stop() {
        guard let port, let source else { return }
        self.port = nil
        self.source = nil
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
    }

    func snapshot() -> Snapshot {
        counts.withLock { $0 }
    }

    func spin(_ seconds: TimeInterval) {
        wake()
        CFRunLoopRunInMode(.defaultMode, seconds, false)
    }

    func spinUntil(timeout: TimeInterval, done: () -> Bool) {
        let start = Date()
        while !done(), Date().timeIntervalSince(start) < timeout {
            wake()
            CFRunLoopRunInMode(.defaultMode, 0.01, false)
        }
    }

    /// Waits until `ready` is true and one more turn of the run loop adds nothing.
    /// A key-down can arrive before its key-up; stopping on the first event would
    /// count the rest as a later leak.
    func spinUntilSettled(timeout: TimeInterval, ready: (Snapshot) -> Bool) {
        let start = Date()
        var last = snapshot()
        while Date().timeIntervalSince(start) < timeout {
            wake()
            CFRunLoopRunInMode(.defaultMode, 0.02, false)
            let now = snapshot()
            if ready(now), now == last {
                return
            }
            last = now
        }
    }

    private func wake() {
        guard let port, !CGEvent.tapIsEnabled(tap: port) else { return }
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func note(_ raw: UInt32) {
        counts.withLock { counts in
            switch raw {
            case CGEventType.keyDown.rawValue:
                counts.keyDown += 1
            case CGEventType.keyUp.rawValue:
                counts.keyUp += 1
            case CGEventType.flagsChanged.rawValue:
                counts.flagsChanged += 1
            default:
                counts.other += 1
            }
        }
    }
}
#endif
