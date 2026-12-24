import Foundation

/// One workout as saved on the phone and in the private log. Written to be read by people too.
public struct WorkoutFile: Codable, Equatable, Identifiable, Sendable {
    public static let currentFormat = 1

    public var format = currentFormat
    /// App version and build.
    public var app: String
    public var program: String
    public var id: UUID
    public var workout: Letter
    public var day: CalendarDay
    public var started: Stamp
    public var ended: Stamp
    /// The reason given for ending early.
    public var endedEarly: SkipReason?
    /// Nobody tapped Finish.
    public var endedByItself: Bool?
    /// The answer to "Does your lower back hurt today?"
    public var backHurts: Bool?
    public var exercises: [ExerciseRecord]
    public var nextWeights: [NextWeight]
    /// The answer to skipping fourth sets for two weeks.
    public var skipFourthSets: Bool?
    /// When that was answered, if later than the workout. The two weeks start then.
    public var skipFourthSetsSince: CalendarDay?

    public struct NextWeight: Codable, Equatable, Sendable {
        public var exercise: Exercise
        public var above: Double
        public var guess: Double
        public var real: Double
    }
}

public struct ExerciseRecord: Codable, Equatable, Sendable, Identifiable {
    public var slot: Slot
    public var planned: Planned
    public var sets: [SetRecord]
    public var pain: [PainRecord]
    /// After pain: did a lighter weight feel fine?
    public var lighterWeight: [LighterWeight]
    /// Exercises done at another weight than planned, and what that means for next time.
    public var changedWeight: [ChangedWeight]
    /// Set when this was corrected after something newer had already changed the weight. The rules go on
    /// using these original values, so that the correction doesn't overwrite newer weights.
    public var rulesUse: Original?

    public var id: Slot { slot }

    public struct Planned: Codable, Equatable, Sendable {
        public var exercise: Exercise
        /// `nil` while finding a weight.
        public var weight: Double?
        public var sets: Int
        public var fewestReps: Int
        public var mostReps: Int
        public var repsLeft: Int
        public var isComingBackFromPain: Bool?
        public var reason: String
    }

    public struct PainRecord: Codable, Equatable, Sendable {
        public var exercise: Exercise
        public var place: Pain.Place
        public var response: PainResponse
        public var weight: Double?
        /// The number of the set that hurt.
        public var set: Int?
    }

    public enum FeltFine: String, Codable, Sendable { case yes, no, notTried }

    public struct LighterWeight: Codable, Equatable, Sendable {
        public var exercise: Exercise
        public var feltFine: FeltFine
        public var weight: Double?
    }

    public struct ChangedWeight: Codable, Equatable, Sendable {
        public var exercise: Exercise
        public var recommended: Double
        public var nextTime: WeightAnswer
    }

    public struct Original: Codable, Equatable, Sendable {
        public var sets: [SetRecord]
        public var lighterWeight: [LighterWeight]
        public var changedWeight: [ChangedWeight]
    }

    /// The reason belongs to the original exercise, so a replacement is looked up in the plan.
    func recommended(_ exercise: Exercise) -> Double? {
        exercise == planned.exercise ? planned.weight
            : changedWeight.first { $0.exercise == exercise }?.recommended
    }
}

public struct SetRecord: Codable, Equatable, Sendable, Identifiable {
    public var number: Int
    /// Place in the whole workout, from 1. `nil` for a skipped set.
    public var order: Int?
    public var exercise: Exercise
    public var weight: Double?
    public var reps: Int?
    /// Good reps left. 4 means 4 or more.
    public var repsLeft: Int?
    /// Missing when the set was logged without Start.
    public var start: Stamp?
    public var end: Stamp?
    public var skipped: SkipReason?
    public var bonus: Bool?
    public var note: String?

    public var id: Int { number }
    public var isDone: Bool { skipped == nil && reps != nil }
}

// MARK: - From a running workout

extension WorkoutState {
    /// - Parameter now: the end, while the workout is still going.
    public func file(app: String, now: Date, zone: TimeZone = .current) -> WorkoutFile {
        let done = lines.flatMap { line in line.doneSets.map { (ref: SetRef(line.slot, $0.number), end: $0.set.end) } }
            .sorted { ($0.end, $0.ref.number, $0.ref.slot.rawValue) < ($1.end, $1.ref.number, $1.ref.slot.rawValue) }
        let places = Dictionary(uniqueKeysWithValues: done.enumerated().map { ($0.element.ref, $0.offset + 1) })

        return WorkoutFile(
            app: app, program: Program.version, id: id, workout: beginning.plan.letter, day: beginning.day,
            started: Stamp(beginning.time, in: zone), ended: Stamp(ended ?? now, in: zone),
            endedEarly: endedEarly, endedByItself: finishedByItself ? true : nil, backHurts: beginning.backHurts,
            exercises: lines.map { record($0, places: places, zone: zone) },
            nextWeights: nextWeights.compactMap { answer in
                answer.real.map {
                    .init(exercise: answer.exercise, above: answer.above, guess: answer.guess, real: $0)
                }
            },
            skipFourthSets: skipFourthSets
        )
    }

    private func record(_ line: Line, places: [SetRef: Int], zone: TimeZone) -> ExerciseRecord {
        let first = line.plan.prescription!
        var record = ExerciseRecord(
            slot: line.slot,
            planned: .init(
                exercise: first.exercise, weight: first.weight, sets: first.sets,
                fewestReps: first.reps.lowerBound, mostReps: first.reps.upperBound, repsLeft: first.repsLeft,
                isComingBackFromPain: first.isComingBackFromPain ? true : nil, reason: first.reason),
            sets: line.sets.sorted { $0.key < $1.key }.map { number, set in
                let done = set.performance
                return SetRecord(
                    number: number, order: places[SetRef(line.slot, number)],
                    exercise: done?.exercise ?? line.exercise, weight: done?.weight, reps: done?.reps,
                    repsLeft: done?.repsLeft, start: done?.start.map { Stamp($0, in: zone) },
                    end: done.map { Stamp($0.end, in: zone) }, skipped: set.skipReason,
                    bonus: number > line.normalSets ? true : nil, note: set.note.isEmpty ? nil : set.note)
            },
            pain: line.pains.map {
                .init(exercise: $0.exercise, place: $0.place, response: $0.response, weight: $0.weight, set: $0.set)
            },
            lighterWeight: [], changedWeight: [])

        for exercise in Set(line.pains.map(\.exercise)).sorted(by: { $0.id < $1.id }) {
            let answer = painAnswers[.init(line.slot, exercise)]
            record.lighterWeight.append(record.lighterWeight(exercise, answered: answer))
        }
        for planned in [line.plan.prescription, line.plan.replacement].compactMap({ $0 }) {
            guard let weight = planned.weight,
                  record.usedAnotherWeight(planned.exercise, than: weight) else { continue }
            record.changedWeight.append(.init(
                exercise: planned.exercise, recommended: weight,
                nextTime: weightAnswers[.init(line.slot, planned.exercise)]
                    ?? (planned.isComingBackFromPain ? .keep : .backToPlan)))
        }
        return record
    }
}

extension ExerciseRecord {
    func done(_ exercise: Exercise) -> [SetRecord] {
        sets.filter { $0.isDone && $0.exercise == exercise && $0.bonus != true }
            .sorted { ($0.order ?? 0, $0.number) < ($1.order ?? 0, $1.number) }
    }

    /// The lightest weight that hurt.
    func hurtAt(_ exercise: Exercise) -> Double? {
        pain.filter { $0.exercise == exercise }.compactMap(\.weight).min()
    }

    func lighterWeight(_ exercise: Exercise, answered: Pain.PainFree?) -> LighterWeight {
        // A lighter weight counts only if it is below every weight that hurt.
        if let hurt = hurtAt(exercise),
           let fine = done(exercise).compactMap(\.weight).filter({ $0 < hurt }).min() {
            return .init(exercise: exercise, feltFine: .yes, weight: fine)
        }
        switch answered {
        case .weight(let weight): return .init(exercise: exercise, feltFine: .yes, weight: weight)
        case .some(.none): return .init(exercise: exercise, feltFine: .no)
        case .notTried, nil: return .init(exercise: exercise, feltFine: .notTried)
        }
    }

    /// After pain, the pain rules decide instead.
    func usedAnotherWeight(_ exercise: Exercise, than recommended: Double) -> Bool {
        !pain.contains { $0.exercise == exercise } && done(exercise).contains { $0.weight != recommended }
    }
}

// MARK: - For the rules

extension WorkoutFile {
    /// What the rules in Progression see.
    public var entries: [LogEntry] {
        var sets: [(order: Int, set: LoggedSet)] = []
        var pains: [Pain] = []
        var changes: [HandChange] = []
        var corrections: [LogEntry] = []

        for record in exercises {
            let original = record.rulesUse
            for set in original?.sets ?? record.sets where set.bonus != true {
                guard set.isDone, let weight = set.weight, let reps = set.reps, let order = set.order else { continue }
                let now = original == nil ? nil : record.sets.first { $0.number == set.number }?.weight
                sets.append((order, LoggedSet(record.slot, set.exercise, weight: weight, reps: reps, repsLeft: set.repsLeft,
                                              correctedWeight: now == weight ? nil : now)))
            }
            let lighter = original?.lighterWeight ?? record.lighterWeight
            for pain in record.pain {
                let answer = lighter.first { $0.exercise == pain.exercise }
                let painFree: Pain.PainFree = switch answer?.feltFine {
                case .yes: answer?.weight.map { .weight($0) } ?? .notTried
                case .no: .none
                case .notTried, nil: .notTried
                }
                pains.append(Pain(record.slot, pain.exercise, pain.place, painFree: painFree,
                                  hurtAt: record.hurtAt(pain.exercise)))
            }
            for change in original?.changedWeight ?? record.changedWeight {
                changes.append(HandChange(record.slot, change.exercise,
                                          change.nextTime == .backToPlan ? .todayOnly : .fromNowOn))
                if change.nextTime == .notAvailable,
                   let real = (original?.sets ?? record.sets).last(where: { $0.isDone && $0.exercise == change.exercise })?
                       .weight, real != change.recommended {
                    corrections.append(.weightCorrected(day, change.exercise, guess: change.recommended, real: real))
                }
            }
        }
        let workout = Workout(day, workout, sets: sets.sorted { $0.order < $1.order }.map(\.set), pains: pains,
                              handChanges: changes, backHurts: backHurts)
        return [.workout(workout)]
            + nextWeights.map { .weightCorrected(day, $0.exercise, guess: $0.guess, real: $0.real) }
            + corrections
            + (skipFourthSets.map { [.fourthSetsAnswer(skipFourthSetsSince ?? day, skip: $0)] } ?? [])
    }

    /// Adds sets, pain and answers that are only in `other`, which is the same workout. Nothing in this one
    /// changes, because it may have been corrected, except that a logged set beats a skipped one.
    func adding(_ other: WorkoutFile) -> WorkoutFile {
        var result = self
        for theirs in other.exercises {
            guard var mine = result[theirs.slot] else { continue }
            let old = mine
            for set in theirs.sets where !mine.sets.contains(where: { $0.number == set.number && ($0.isDone || !set.isDone) }) {
                mine.sets.removeAll { $0.number == set.number }
                mine.sets.append(set)
            }
            mine.sets.sort { $0.number < $1.number }
            for pain in theirs.pain where !mine.pain.contains(where: {
                // Its weight may have been corrected here.
                $0 == pain || $0.set != nil && ($0.set, $0.exercise, $0.place, $0.response) == (pain.set, pain.exercise, pain.place, pain.response)
            }) { mine.pain.append(pain) }
            for lighter in theirs.lighterWeight where !mine.lighterWeight.contains(where: { $0.exercise == lighter.exercise }) {
                mine.lighterWeight.append(lighter)
            }
            guard mine != old else { continue }
            mine.settleAnswers(before: old)
            for set in theirs.sets {
                if let index = mine.sets.firstIndex(where: { $0.number == set.number }) { mine.sets[index].order = set.order }
            }
            result[theirs.slot] = mine
        }
        for answer in other.nextWeights
        where !result.nextWeights.contains(where: { $0.exercise == answer.exercise && $0.above == answer.above }) {
            result.nextWeights.append(answer)
        }
        if result.skipFourthSets == nil {
            result.skipFourthSets = other.skipFourthSets
            result.skipFourthSetsSince = other.skipFourthSetsSince
        }
        if result != self { result.ended = max(ended, other.ended) }
        return result
    }

    public var doneCount: Int { exercises.reduce(0) { $0 + $1.sets.count(where: \.isDone) } }
    public var hasPain: Bool { exercises.contains { !$0.pain.isEmpty } }
    public var minutes: Int { max(1, Int((ended.date.timeIntervalSince(started.date) / 60).rounded())) }

    public subscript(slot: Slot) -> ExerciseRecord? {
        get { exercises.first { $0.slot == slot } }
        set {
            guard let index = exercises.firstIndex(where: { $0.slot == slot }), let newValue else { return }
            exercises[index] = newValue
        }
    }

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }()
}
