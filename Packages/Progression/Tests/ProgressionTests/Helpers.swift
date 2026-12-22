@testable import Progression

// Every weight and workout in these tests is made up.

let start = CalendarDay(2030, 1, 7)

func sets(_ slot: Slot, _ exercise: Exercise? = nil, at weight: Double, _ reps: [Int], left: [Int?]) -> [LoggedSet] {
    zip(reps, left).map {
        LoggedSet(slot, exercise ?? Program.rules(for: slot).exercise, weight: weight, reps: $0, repsLeft: $1)
    }
}

func sets(_ slot: Slot, _ exercise: Exercise? = nil, at weight: Double, _ reps: [Int], left: Int = 2) -> [LoggedSet] {
    sets(slot, exercise, at: weight, reps, left: reps.map { _ in left })
}

/// Follows one exercise through a series of weekly workouts.
struct Weekly {
    let slot: Slot
    var settings: Settings
    var log: [LogEntry] = []
    var day = start

    init(_ slot: Slot, at weight: Double?, settings: Settings = Settings()) {
        self.slot = slot
        self.settings = settings
        if let weight { self.settings.startingWeights[.init(slot, Program.rules(for: slot).exercise)] = weight }
    }

    var coach: Coach { Coach(settings: settings, log: log) }
    var plan: SlotPlan { coach.plan(for: slot, on: day) }
    var next: Double? { plan.prescription?.weight }
    var reason: String { plan.prescription?.reason ?? plan.change ?? "" }

    /// Does the planned exercise at the planned weight.
    mutating func did(_ reps: Int..., left: Int = 2) {
        let today = plan.prescription!
        add(sets(slot, today.exercise, at: today.weight!, reps, left: left))
    }

    mutating func did(_ reps: Int..., left: [Int?]) {
        let today = plan.prescription!
        add(sets(slot, today.exercise, at: today.weight!, reps, left: left))
    }

    mutating func add(
        _ sets: [LoggedSet], pains: [Pain] = [], change: HandChange.Scope? = nil, backHurts: Bool? = nil
    ) {
        let rules = Program.rules(for: slot)
        log.append(.workout(Workout(
            day, rules.letter, sets: sets, pains: pains,
            handChanges: change.map { [HandChange(slot, rules.exercise, $0)] } ?? [], backHurts: backHurts
        )))
        day = day + 7
    }

    /// Does the planned sets, then reports pain.
    mutating func hurt(_ place: Pain.Place = .elsewhere, _ painFree: Pain.PainFree, reps: Int...) {
        let today = plan.prescription!
        add(sets(slot, today.exercise, at: today.weight!, reps),
            pains: [Pain(slot, today.exercise, place, painFree: painFree)])
    }

    /// Reports pain before the first set.
    mutating func hurtInWarmUp() {
        add([], pains: [Pain(slot, Program.rules(for: slot).exercise, .elsewhere)])
    }

    mutating func wait(_ days: Int) { day = day + days }
}
