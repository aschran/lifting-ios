import Foundation

/// Ignores taps that arrive just after the screen changed, so a double tap can't log the next set too.
struct TapGuard {
    static let pause: TimeInterval = 1
    private var changedAt = Date.distantPast

    mutating func changed(now: Date) { changedAt = now }

    mutating func note(_ old: WorkoutState, _ new: WorkoutState, now: Date) {
        if old.phase != new.phase || old.current != new.current || old.completion != new.completion { changedAt = now }
    }

    func allows(_ state: WorkoutState, now: Date) -> Bool {
        var changes = [changedAt]
        // These change the screen by themselves.
        if case .rest(let rest) = state.phase { changes += [rest.end, rest.lockedUntil] }
        return !changes.contains { (0..<Self.pause).contains(now.timeIntervalSince($0)) }
    }
}
