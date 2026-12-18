import Foundation
import os

/// The emergency process exit may run once. Cancel and the timer share one claim,
/// so a late timer cannot exit after the keyboard is already back.
nonisolated struct KillClaim: Sendable {
    private let armed = OSAllocatedUnfairLock(initialState: true)

    func take() -> Bool {
        armed.withLock { value in
            if value {
                value = false
                return true
            }
            return false
        }
    }
}

/// Lock timing with no AppKit and no event tap. The phase stays arming after the
/// pause ends until the caller reports that the tap was installed or refused.
nonisolated struct CleaningSession: Equatable {
    enum Phase: Equatable {
        case ready
        case arming(fireAt: Date, duration: CleanDuration)
        case locked(deadline: Date, duration: CleanDuration, failedChecks: Int)
    }

    enum Effect: Equatable {
        case none
        case needPermission
        case beginArming(CleanDuration)
        case installTap(CleanDuration)
        case installFailed
        case release(ReleaseReason)
    }

    enum ReleaseReason: Equatable {
        case timer
        case unlock
        case quit
        case tapLost
        case cancelledArming
    }

    static let failedChecksBeforeGiveUp = 3

    var phase: Phase = .ready

    mutating func lockTapped(now: Date, duration: CleanDuration, trusted: Bool) -> Effect {
        guard case .ready = phase else { return .none }
        guard trusted else { return .needPermission }
        phase = .arming(
            fireAt: now.addingTimeInterval(TimeInterval(Timing.armingSeconds)),
            duration: duration
        )
        return .beginArming(duration)
    }

    mutating func cancel() -> Effect {
        guard case .arming = phase else { return .none }
        phase = .ready
        return .release(.cancelledArming)
    }

    mutating func tapInstalled(now: Date) -> Effect {
        guard case .arming(_, let duration) = phase else { return .none }
        phase = .locked(
            deadline: now.addingTimeInterval(TimeInterval(duration.seconds)),
            duration: duration,
            failedChecks: 0
        )
        return .none
    }

    mutating func tapInstallFailed() -> Effect {
        guard case .arming = phase else { return .none }
        phase = .ready
        return .installFailed
    }

    mutating func tick(now: Date, tapEnabled: Bool) -> Effect {
        switch phase {
        case .ready:
            return .none
        case .arming(let fireAt, let duration):
            if now < fireAt {
                return .none
            }
            return .installTap(duration)
        case .locked(let deadline, let duration, let failed):
            if now >= deadline {
                phase = .ready
                return .release(.timer)
            }
            if tapEnabled {
                if failed != 0 {
                    phase = .locked(deadline: deadline, duration: duration, failedChecks: 0)
                }
                return .none
            }
            let next = failed + 1
            if next >= Self.failedChecksBeforeGiveUp {
                phase = .ready
                return .release(.tapLost)
            }
            phase = .locked(deadline: deadline, duration: duration, failedChecks: next)
            return .none
        }
    }

    mutating func unlock() -> Effect {
        switch phase {
        case .ready:
            return .none
        case .arming:
            phase = .ready
            return .release(.cancelledArming)
        case .locked:
            phase = .ready
            return .release(.unlock)
        }
    }

    mutating func quit() -> Effect {
        switch phase {
        case .ready:
            return .none
        case .arming:
            phase = .ready
            return .release(.cancelledArming)
        case .locked:
            phase = .ready
            return .release(.quit)
        }
    }
}
