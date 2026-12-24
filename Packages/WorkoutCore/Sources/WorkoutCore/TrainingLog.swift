import Foundation

/// Something that changes the plan outside a workout.
public struct Change: Codable, Equatable, Identifiable, Sendable {
    public enum Kind: Equatable, Sendable {
        case backPain(began: CalendarDay)
        case weight(Slot, Exercise, Double)
        /// Learned in a workout that was then deleted. The machine's weights are still real.
        case nextWeight(Exercise, guess: Double, real: Double)
    }

    public var id: UUID
    public var at: Stamp
    public var kind: Kind

    public init(id: UUID = UUID(), at: Stamp, _ kind: Kind) {
        self.id = id
        self.at = at
        self.kind = kind
    }

    var entry: LogEntry {
        switch kind {
        case .backPain(let day): .backPain(began: day, reported: at.day)
        case .weight(let slot, let exercise, let weight): .weightSet(at.day, slot, exercise, weight)
        case .nextWeight(let exercise, let guess, let real): .weightCorrected(at.day, exercise, guess: guess, real: real)
        }
    }

    private enum Keys: String, CodingKey { case id, at, type, began, slot, exercise, weight, guess }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: Keys.self)
        id = try values.decode(UUID.self, forKey: .id)
        at = try values.decode(Stamp.self, forKey: .at)
        switch try values.decode(String.self, forKey: .type) {
        case "backPain": kind = .backPain(began: try values.decode(CalendarDay.self, forKey: .began))
        case "weight":
            kind = .weight(try values.decode(Slot.self, forKey: .slot), try values.decode(Exercise.self, forKey: .exercise),
                           try values.decode(Double.self, forKey: .weight))
        case "nextWeight":
            kind = .nextWeight(try values.decode(Exercise.self, forKey: .exercise),
                               guess: try values.decode(Double.self, forKey: .guess),
                               real: try values.decode(Double.self, forKey: .weight))
        case let other:
            throw DecodingError.dataCorruptedError(forKey: .type, in: values, debugDescription: "Unknown change: \(other)")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: Keys.self)
        try values.encode(id, forKey: .id)
        try values.encode(at, forKey: .at)
        switch kind {
        case .backPain(let began):
            try values.encode("backPain", forKey: .type)
            try values.encode(began, forKey: .began)
        case .weight(let slot, let exercise, let weight):
            try values.encode("weight", forKey: .type)
            try values.encode(slot, forKey: .slot)
            try values.encode(exercise, forKey: .exercise)
            try values.encode(weight, forKey: .weight)
        case .nextWeight(let exercise, let guess, let real):
            try values.encode("nextWeight", forKey: .type)
            try values.encode(exercise, forKey: .exercise)
            try values.encode(guess, forKey: .guess)
            try values.encode(real, forKey: .weight)
        }
    }
}

/// Where every exercise stood at one moment. When the program changes, the new rules go on from the last
/// one of these, so workouts done under the old rules are never judged again.
public struct Checkpoint: Codable, Equatable, Sendable {
    public var program: String
    /// `Program.logicVersion`
    public var logic: Int
    /// Sets, reps and reps to leave of every line at the time: "4 x 5-8, 2 left"
    public var targets: [String: String]
    /// Everything up to and including then is already in it.
    public var through: Stamp
    public var coach: Coach

    static var currentTargets: [String: String] {
        Dictionary(uniqueKeysWithValues: Program.slots.map { rules in
            let other = rules.replacementReps.map { ", replacement \($0.lowerBound)-\($0.upperBound)" } ?? ""
            return (rules.slot.rawValue, "\(rules.sets) x \(rules.reps.lowerBound)-\(rules.reps.upperBound), \(rules.repsLeft) left\(other)")
        })
    }

    /// For a program or logic that isn't the one it was made with.
    func updated() -> Checkpoint {
        let changed = Program.slots.map(\.slot).filter { targets[$0.rawValue] != Self.currentTargets[$0.rawValue] }
        var copy = self
        copy.coach = coach.movingToNewProgram(changed: Set(changed))
        return copy
    }
}

/// Everything the next weights depend on.
public struct TrainingLog: Equatable, Sendable {
    public var settings: Settings
    /// Oldest first.
    public private(set) var workouts: [WorkoutFile]
    public private(set) var changes: [Change]
    public var base: Checkpoint?

    public init(settings: Settings = Settings(), workouts: [WorkoutFile] = [], changes: [Change] = [], base: Checkpoint? = nil) {
        self.base = base
        self.settings = settings
        self.workouts = workouts.sorted { ($0.started, $0.id.uuidString) < ($1.started, $1.id.uuidString) }
        self.changes = changes
    }

    /// Adds a workout, or replaces it if it is already there.
    public mutating func save(_ workout: WorkoutFile) {
        self = TrainingLog(settings: settings, workouts: workouts.filter { $0.id != workout.id } + [workout], changes: changes,
                           base: base)
    }

    public mutating func add(_ change: Change) { changes.append(change) }

    public subscript(id: UUID) -> WorkoutFile? { workouts.first { $0.id == id } }

    /// In the order things happened.
    public var entries: [LogEntry] {
        let all = workouts.map { (at: $0.started, order: 1, entries: $0.entries) }
            + changes.map { (at: $0.at, order: 0, entries: [$0.entry]) }
        return all.filter { entry in base.map { entry.at > $0.through } ?? true }.enumerated()
            .sorted { ($0.element.at, $0.element.order, $0.offset) < ($1.element.at, $1.element.order, $1.offset) }
            .flatMap(\.element.entries)
    }

    public var coach: Coach {
        base.map { Coach(continuing: $0.coach, log: entries) } ?? Coach(settings: settings, log: entries)
    }

    /// Just before a workout, and before weights set by hand for that day.
    func checkpoint(program: String, logic: Int, before started: Stamp) -> Checkpoint {
        Checkpoint(program: program, logic: logic, targets: Checkpoint.currentTargets,
                   through: Stamp(started.date - 2), coach: context(before: Stamp(started.date - 1)).coach(adding: []))
    }

    /// With everything so far, for a later change of program.
    func checkpoint(program: String, logic: Int) -> Checkpoint {
        let latest = [workouts.last?.started, changes.map(\.at).max(), base?.through].compactMap { $0 }.max() ?? Stamp(.distantPast)
        return Checkpoint(program: program, logic: logic, targets: Checkpoint.currentTargets, through: latest, coach: coach)
    }

    /// Whether something newer has already changed this exercise's weight, so that correcting an old
    /// workout must leave the weight alone.
    public func isSuperseded(_ workout: WorkoutFile, _ slot: Slot, _ exercise: Exercise) -> Bool {
        let isBack = exercise == .squat || exercise == .hipExtension
        let newer = workouts.filter { $0.started > workout.started }
        for other in newer {
            for record in other.exercises {
                let hurt = record.pain.contains { $0.exercise == exercise }
                if record.slot == slot && (hurt || !record.done(exercise).isEmpty) { return true }
                // Both bench days share pain.
                if exercise == .bench && hurt { return true }
                if isBack && record.pain.contains(where: { $0.place == .lowerBack }) { return true }
            }
            if isBack && other.backHurts == true { return true }
        }
        return changes.contains { change in
            guard change.at > workout.started else { return false }
            return switch change.kind {
            case .weight(slot, exercise, _): true
            case .backPain: isBack
            default: false
            }
        }
    }

    /// Changes a saved workout. Where something newer has set the weight since, the rules keep using
    /// the original values.
    public mutating func edit(_ id: UUID, _ slot: Slot, _ change: (inout ExerciseRecord) -> Void) {
        guard var workout = self[id], let old = workout[slot] else { return }
        var new = old
        change(&new)
        let touched = Set((old.sets + new.sets).map(\.exercise))
        let isSuperseded = new.rulesUse != nil || touched.contains { isSuperseded(workout, slot, $0) }
        if !isSuperseded { new.correctPain(before: old) }
        new.settleAnswers(before: old)
        guard new != old else { return }
        if new.rulesUse == nil, isSuperseded {
            new.rulesUse = .init(sets: old.sets, lighterWeight: old.lighterWeight, changedWeight: old.changedWeight)
        }
        workout[slot] = new
        save(workout)
    }

    /// The latest time an exercise was done, for "Last time".
    public func lastTime(_ slot: Slot, _ exercise: Exercise) -> (day: CalendarDay, sets: [SetRecord])? {
        for workout in workouts.reversed() {
            if let done = workout[slot]?.sets.filter({ $0.isDone && $0.exercise == exercise }), !done.isEmpty {
                return (workout.day, done)
            }
        }
        return nil
    }
}

extension ExerciseRecord {
    /// If a set that was corrected had the weight that hurt, it really hurt at the lighter one.
    fileprivate mutating func correctPain(before old: ExerciseRecord) {
        for set in old.sets {
            guard let was = set.weight, let now = sets.first(where: { $0.number == set.number })?.weight, now < was else { continue }
            for index in pain.indices where pain[index].exercise == set.exercise && pain[index].weight == was { pain[index].weight = now }
        }
    }

    /// After sets change, answers that no longer apply go away, and new differences get the usual answer.
    /// - Parameter old: before the sets changed.
    mutating func settleAnswers(before old: ExerciseRecord) {
        for (index, lighter) in lighterWeight.enumerated() {
            // An answer that came from the sets follows them. One that was given stays.
            func fromSets(_ record: ExerciseRecord) -> LighterWeight { record.lighterWeight(lighter.exercise, answered: nil) }
            if fromSets(old).feltFine == .yes || fromSets(self).feltFine == .yes { lighterWeight[index] = fromSets(self) }
        }
        let plannedWeights = [(planned.exercise, planned.weight)] + changedWeight.map { ($0.exercise, $0.recommended) }
        var result: [ChangedWeight] = []
        for (exercise, weight) in plannedWeights {
            guard let weight, usedAnotherWeight(exercise, than: weight),
                  !result.contains(where: { $0.exercise == exercise }) else { continue }
            result.append(changedWeight.first { $0.exercise == exercise } ?? .init(
                exercise: exercise, recommended: weight,
                nextTime: planned.isComingBackFromPain == true ? .keep : .backToPlan))
        }
        changedWeight = result
    }
}
