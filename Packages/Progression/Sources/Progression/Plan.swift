/// What to lift, and why.
public struct Prescription: Equatable, Codable, Sendable {
    public enum Target: Equatable, Codable, Sendable {
        case weight(Double)
        /// Start light and add weight until a set ends in the rep range with the intended reps left.
        /// The old weight is only a hint.
        case find(old: Double?)
    }

    /// "What's the next weight after `above` on this machine?" Log the answer as
    /// `LogEntry.weightCorrected`, even when the guess was right. The answer can change the plan, to more
    /// than the guess or to staying put. Without one, the guess stands.
    public struct NextWeightQuestion: Equatable, Codable, Sendable {
        public let above: Double
        public let guess: Double
    }

    public let exercise: Exercise
    public let target: Target
    public let sets: Int
    public let bonusSets: Int
    public let reps: ClosedRange<Int>
    public let repsLeft: Int
    /// Seconds.
    public let rest: Int
    public let warmUps: [Program.WarmUp]
    /// While finding a weight: where the last workout left off.
    public let lastTried: Double?
    /// The weight that hurt last time, while finding a weight.
    public let lastHurt: Double?
    /// Set when the exercise is ready to go up but its next weight is only a guess.
    public let nextWeightQuestion: NextWeightQuestion?
    /// Working back up after pain: a lighter return to an earlier weight, or hip extensions restarted after
    /// back pain. Not a first slow start, and not a return from time off. While true, a weight changed by hand
    /// should count as `HandChange.Scope.fromNowOn` unless the person says otherwise.
    public let isComingBackFromPain: Bool
    /// One or two sentences for the person lifting.
    public let reason: String

    /// `nil` when the weight has to be found.
    public var weight: Double? {
        if case .weight(let weight) = target { weight } else { nil }
    }
}

public struct SlotPlan: Equatable, Codable, Sendable {
    public let slot: Slot
    /// What to do. `nil` means skip this exercise.
    public let prescription: Prescription?
    /// Ready in case the original hurts or is unavailable. `nil` if there is none or it is already in use.
    public let replacement: Prescription?
    /// Why the original isn't used, when it isn't.
    public let change: String?
    /// The earliest day the original can return, when a date is known.
    public let returns: CalendarDay?

    public init(slot: Slot, prescription: Prescription?, replacement: Prescription?, change: String?, returns: CalendarDay?) {
        self.slot = slot
        self.prescription = prescription
        self.replacement = replacement
        self.change = change
        self.returns = returns
    }
}

public struct WorkoutPlan: Equatable, Codable, Sendable {
    public let letter: Letter
    public let slots: [SlotPlan]
    /// Ask "Does your lower back hurt?" and put the answer in `Workout.backHurts`.
    public let asksAboutBack: Bool
    /// Exercises that are slipping together. When not empty, suggest skipping the fourth squat and
    /// bench sets for two weeks and log the answer.
    public let slipping: [Exercise]
}
