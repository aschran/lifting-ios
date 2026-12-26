import Foundation

public struct PopUpFix: Equatable, Sendable {
    public var ref: SetRef
    public var reps: Int
    public var repsLeft: Int?
}

/// What the Dynamic Island and the lock screen show. Made by the app and drawn by the widget.
public struct PopUp: Codable, Hashable, Sendable {
    public enum Mode: Codable, Hashable, Sendable {
        /// No timer: the first set of an exercise, or its warm-up.
        case ready
        case resting(start: Date, end: Date, isLocked: Bool)
        /// `start` is `nil` for a set logged without Start.
        case lifting(start: Date?)
        case fixing(restEnd: Date?)
        case done
    }

    public var mode: Mode
    /// "Bench 185, set 3"
    public var title: String
    /// "8 reps · 2 RIR"
    public var target: String
    /// "7 reps · 2 RIR", or empty after a skipped set.
    public var saved: String
    public var reps: Int
    /// The button with the outline.
    public var repsLeft: Int
    /// The rest is over. `nil` means no. Set when the app is awake then, because the system often doesn't redraw by itself.
    public var isOver: Bool?

    public init(mode: Mode, title: String, target: String, saved: String, reps: Int, repsLeft: Int) {
        self.mode = mode
        self.title = title
        self.target = target
        self.saved = saved
        self.reps = reps
        self.repsLeft = repsLeft
    }
}

extension PhoneModel {
    /// `nil` when no workout is going on.
    public var popUp: PopUp? {
        guard let state = session?.state else { return nil }
        guard let current = state.current, let line = state[current.ref.slot] else {
            return PopUp(mode: .done, title: "All done", target: "Tap to finish", saved: "", reps: 0, repsLeft: 0)
        }
        let name = current.ref.number > line.normalSets ? "bonus set" : "set \(current.ref.number)"
        var result = PopUp(
            mode: .ready, title: "\(line.exercise.shortTitle) \(line.exercise.shortLabel(line.weight)), \(name)",
            target: line.now.targetLabel, saved: state.lastLogged.flatMap(state.set)?.performance?.label ?? "",
            reps: draftReps, repsLeft: line.now.repsLeft)
        switch state.phase {
        case .running(let running): result.mode = .lifting(start: running.start)
        case .rest(let rest):
            result.mode = .resting(start: rest.start, end: rest.end, isLocked: rest.isLocked(at: now()))
            // The Watch's clock may be a moment ahead when it says so.
            if rest.end <= now() + 1 { result.isOver = true }
            if let fix = popUpFix, let done = state[fix.ref.slot] {
                result.mode = .fixing(restEnd: rest.end)
                result.title = "Fix last set"
                result.reps = fix.reps
                result.repsLeft = fix.repsLeft ?? done.now.repsLeft
            }
        default: break
        }
        return result
    }
}
