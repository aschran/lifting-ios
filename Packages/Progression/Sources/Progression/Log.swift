/// One working set. Warm-ups are not logged.
public struct LoggedSet: Equatable, Codable, Sendable {
    public var slot: Slot
    /// What was really done: the slot's exercise or its replacement.
    public var exercise: Exercise
    public var weight: Double
    public var reps: Int
    /// 4 means 4 or more. `nil` means it was not logged.
    public var repsLeft: Int?
    /// What was really lifted, when `weight` was a slip that was corrected after newer workouts. The rules
    /// keep `weight`, so newer weights don't change, but it isn't taken for a real weight of the machine.
    public var correctedWeight: Double?

    public init(
        _ slot: Slot, _ exercise: Exercise, weight: Double, reps: Int, repsLeft: Int?, correctedWeight: Double? = nil
    ) {
        self.correctedWeight = correctedWeight
        self.slot = slot
        self.exercise = exercise
        self.weight = weight
        self.reps = reps
        self.repsLeft = repsLeft
    }
}

public struct Pain: Equatable, Codable, Sendable {
    public enum Place: String, Codable, Sendable { case lowerBack, elsewhere }

    /// Did a lighter weight feel fine? A shorter range at the same weight doesn't count, because the full
    /// range hurt. A `weight` that isn't lighter than what hurt is treated as `notTried`.
    public enum PainFree: Equatable, Codable, Sendable {
        case weight(Double)
        case none
        case notTried
    }

    public var slot: Slot
    public var exercise: Exercise
    public var place: Place
    public var painFree: PainFree
    /// The lightest weight that hurt, when a lighter one was tried and hurt too. `nil` means all of them.
    public var hurtAt: Double?

    public init(
        _ slot: Slot, _ exercise: Exercise, _ place: Place, painFree: PainFree = .notTried, hurtAt: Double? = nil
    ) {
        self.hurtAt = hurtAt
        self.slot = slot
        self.exercise = exercise
        self.place = place
        self.painFree = painFree
    }
}

/// A weight changed by hand during a workout.
public struct HandChange: Equatable, Codable, Sendable {
    public enum Scope: String, Codable, Sendable { case todayOnly, fromNowOn }

    public var slot: Slot
    public var exercise: Exercise
    public var scope: Scope

    public init(_ slot: Slot, _ exercise: Exercise, _ scope: Scope) {
        self.slot = slot
        self.exercise = exercise
        self.scope = scope
    }
}

public struct Workout: Equatable, Codable, Sendable {
    public var day: CalendarDay
    public var letter: Letter
    /// In the order they were done.
    public var sets: [LoggedSet]
    public var pains: [Pain]
    public var handChanges: [HandChange]
    /// The answer to "Does your lower back hurt?", asked only when `WorkoutPlan.asksAboutBack` is true.
    public var backHurts: Bool?

    public init(
        _ day: CalendarDay, _ letter: Letter, sets: [LoggedSet], pains: [Pain] = [],
        handChanges: [HandChange] = [], backHurts: Bool? = nil
    ) {
        self.day = day
        self.letter = letter
        self.sets = sets
        self.pains = pains
        self.handChanges = handChanges
        self.backHurts = backHurts
    }
}

public enum LogEntry: Equatable, Codable, Sendable {
    case workout(Workout)
    /// Lower back pain noticed outside a workout, on the day it started.
    /// - Parameter reported: when it was said, if that was later. The day it began decides about the four weeks.
    ///   Squats and hip extensions restart lighter from the report, so workouts in between don't undo that.
    case backPain(began: CalendarDay, reported: CalendarDay? = nil)
    /// A weight set by hand outside a workout.
    case weightSet(CalendarDay, Slot, Exercise, Double)
    /// The answer to `NextWeightQuestion`, or a suggested weight that doesn't exist and the nearest real one. The whole log is judged again with
    /// the real weight. So if the next step turns out to be big, the stricter test for big steps applies,
    /// and the weight goes back down if that test wasn't met.
    case weightCorrected(CalendarDay, Exercise, guess: Double, real: Double)
    /// The answer to the suggestion to skip the fourth squat and bench sets for two weeks.
    case fourthSetsAnswer(CalendarDay, skip: Bool)

    public var day: CalendarDay {
        switch self {
        case .workout(let workout): workout.day
        case .backPain(let began, let reported): max(began, reported ?? began)
        case .weightSet(let day, _, _, _), .weightCorrected(let day, _, _, _),
             .fourthSetsAnswer(let day, _): day
        }
    }
}
