/// One working set. Warm-ups are not logged.
public struct LoggedSet: Equatable, Sendable {
    public var slot: Slot
    /// What was really done: the slot's exercise or its replacement.
    public var exercise: Exercise
    public var weight: Double
    public var reps: Int
    /// 4 means 4 or more. `nil` means it was not logged.
    public var repsLeft: Int?

    public init(_ slot: Slot, _ exercise: Exercise, weight: Double, reps: Int, repsLeft: Int?) {
        self.slot = slot
        self.exercise = exercise
        self.weight = weight
        self.reps = reps
        self.repsLeft = repsLeft
    }
}

public struct Pain: Equatable, Sendable {
    public enum Place: Sendable { case lowerBack, elsewhere }

    /// Did a lighter weight feel fine? A shorter range at the same weight doesn't count, because the full
    /// range hurt. A `weight` that isn't lighter than what hurt is treated as `notTried`.
    public enum PainFree: Equatable, Sendable {
        case weight(Double)
        case none
        case notTried
    }

    public var slot: Slot
    public var exercise: Exercise
    public var place: Place
    public var painFree: PainFree

    public init(_ slot: Slot, _ exercise: Exercise, _ place: Place, painFree: PainFree = .notTried) {
        self.slot = slot
        self.exercise = exercise
        self.place = place
        self.painFree = painFree
    }
}

/// A weight changed by hand during a workout.
public struct HandChange: Equatable, Sendable {
    public enum Scope: Sendable { case todayOnly, fromNowOn }

    public var slot: Slot
    public var exercise: Exercise
    public var scope: Scope

    public init(_ slot: Slot, _ exercise: Exercise, _ scope: Scope) {
        self.slot = slot
        self.exercise = exercise
        self.scope = scope
    }
}

public struct Workout: Equatable, Sendable {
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

public enum LogEntry: Equatable, Sendable {
    case workout(Workout)
    /// Lower back pain noticed outside a workout, on the day it started.
    case backPain(began: CalendarDay)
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
        case .backPain(let day), .weightSet(let day, _, _, _), .weightCorrected(let day, _, _, _),
             .fourthSetsAnswer(let day, _): day
        }
    }
}
