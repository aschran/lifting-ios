import Foundation

/// What the rules need from before this workout. Small enough to send to the Watch.
public struct RulesContext: Codable, Equatable, Sendable {
    public var settings: Settings
    public var entries: [LogEntry]
    /// Changes made since it started that only count next time, such as a weight set in Settings.
    public var later: [LogEntry]
    /// Where the rules start from, after a change of program.
    public var base: Coach?

    public init(settings: Settings = Settings(), entries: [LogEntry] = [], later: [LogEntry] = [], base: Coach? = nil) {
        self.base = base
        self.settings = settings
        self.entries = entries
        self.later = later
    }
}

extension RulesContext {
    func coach(adding new: [LogEntry]) -> Coach {
        base.map { Coach(continuing: $0, log: entries + new) } ?? Coach(settings: settings, log: entries + new)
    }
}

/// One of the questions at the end of a workout. None has to be answered.
public enum EndQuestion: Equatable, Sendable, Identifiable {
    /// Did a lighter weight than `hurtAt` feel fine?
    case pain(Slot, Exercise, hurtAt: Double?, switched: Bool)
    /// - `canBeMissing`: whether to offer "isn't available". Barbells, chin-ups and hip extensions can always be loaded.
    case weight(Slot, Exercise, used: Double, recommended: Double, canBeMissing: Bool, isComingBack: Bool)
    case fourthSets([Exercise])

    public var id: String {
        switch self {
        case .pain(let slot, let exercise, _, _): "pain-\(slot.rawValue)-\(exercise.id)"
        case .weight(let slot, let exercise, _, _, _, _): "weight-\(slot.rawValue)-\(exercise.id)"
        case .fourthSets: "fourthSets"
        }
    }
}

/// The question asked right after a machine exercise.
public struct MachineQuestion: Hashable, Sendable {
    public let slot: Slot
    public let exercise: Exercise
    public let above: Double
    public let guess: Double
    /// Otherwise the answer decides whether it does.
    public let isGoingUp: Bool
}

/// What an exercise should be next time.
public struct NextTime: Hashable, Sendable, Identifiable {
    public let slot: Slot
    public let exercise: Exercise
    /// `nil` while paused, or when the weight has to be found.
    public let weight: Double?
    public let isPaused: Bool
    /// Before today, when it goes up.
    public let upFrom: Double?
    public let reason: String
    /// A big next step that could be chosen anyway.
    public let bigStep: Double?

    public var id: Slot { slot }
}

/// A workout together with what the rules make of it. Works the same on both devices.
public struct Session: Sendable {
    public let context: RulesContext
    public private(set) var events: [Event]
    public private(set) var state: WorkoutState

    public init?(context: RulesContext, events: [Event]) {
        guard let state = WorkoutState(events) else { return nil }
        self.context = context
        self.events = events
        self.state = state
    }

    /// Adds events that aren't known yet.
    public mutating func merge(_ new: [Event]) {
        let known = Set(events.map(\.id))
        let added = new.filter { !known.contains($0.id) && $0.workout == state.id }
        guard !added.isEmpty, let merged = WorkoutState(events + added) else { return }
        events += added
        state = merged
    }

    /// An event later than all known ones, even if the other device's clock is ahead.
    public func event(_ action: Action, on device: Device, now: Date) -> Event {
        let latest = events.map(\.at).max() ?? .distantPast
        return Event(workout: state.id, at: max(now, latest + 0.001), device: device, action)
    }

    /// The rules after this workout, as it stands.
    public func coach(now: Date) -> Coach { Self.coach(context, state.file(app: "", now: now)) }

    static func coach(_ context: RulesContext, _ file: WorkoutFile) -> Coach {
        context.coach(adding: file.entries + context.later)
    }

    // MARK: - The next weight on a machine

    /// Asked once the exercise is done, and gone when the next one is.
    public func machineQuestion(now: Date) -> MachineQuestion? {
        guard let completion = state.completion, !completion.station.isBonusSet, state.endedEarly == nil else { return nil }
        let coach = coach(now: now)
        for slot in completion.station.slots {
            guard let line = state[slot], line.isDone, line.pains.isEmpty, !line.doneSets.isEmpty,
                  let next = coach.plan(for: slot, on: state.beginning.day).prescription(for: line.exercise),
                  let question = next.nextWeightQuestion,
                  !state.nextWeights.contains(where: { $0.exercise == line.exercise && $0.above == question.above })
            else { continue }
            return MachineQuestion(slot: slot, exercise: line.exercise, above: question.above, guess: question.guess,
                                   isGoingUp: (next.weight ?? 0) > question.above)
        }
        return nil
    }

    /// Said right after answering: "Big jump. Stay at 110 for now."
    public func reply(to question: MachineQuestion, now: Date) -> String {
        let next = coach(now: now).plan(for: question.slot, on: state.beginning.day).prescription(for: question.exercise)?.weight
        guard let next, next > question.above else {
            return "Big jump. Stay at \(Exercise.number(question.above)) for now."
        }
        return "\(question.exercise.title) goes to \(Exercise.number(next)) next time."
    }

    // MARK: - At the end

    public func questions(now: Date) -> [EndQuestion] {
        Self.questions(context, state.file(app: "", now: now))
    }

    static func questions(_ context: RulesContext, _ file: WorkoutFile) -> [EndQuestion] {
        var result: [EndQuestion] = []
        for record in file.exercises {
            for lighter in record.lighterWeight where record.asksAboutLighterWeight(lighter.exercise) {
                let switched = record.pain.contains { $0.exercise == lighter.exercise && $0.response == .switched }
                result.append(.pain(record.slot, lighter.exercise, hurtAt: record.hurtAt(lighter.exercise), switched: switched))
            }
            for change in record.changedWeight {
                guard let used = record.done(change.exercise).last?.weight else { continue }
                // Nothing to ask if both answers lead to the same weight, as when the planned weight was
                // only lighter for one day.
                func next(_ answer: WeightAnswer) -> Double? {
                    var copy = file
                    copy[record.slot]!.setAnswer(answer, for: change.exercise)
                    return coach(context, copy).plan(for: record.slot, on: file.day).prescription(for: change.exercise)?.weight
                }
                let back = next(.backToPlan)
                guard back != next(.keep) else { continue }
                result.append(.weight(
                    record.slot, change.exercise, used: used, recommended: back ?? change.recommended,
                    // On a day that was only planned lighter, the usual weight isn't the one that was missing.
                    canBeMissing: !change.exercise.isBarbell && !change.exercise.isBodyweight
                        && (back ?? change.recommended) == change.recommended,
                    isComingBack: record.planned.isComingBackFromPain == true))
            }
        }
        var unanswered = file
        unanswered.skipFourthSets = nil
        let slipping = coach(context, unanswered).plan(on: file.day).slipping
        if !slipping.isEmpty { result.append(.fourthSets(slipping)) }
        return result
    }

    // MARK: - Next time

    public func nextTime(now: Date) -> [NextTime] { Self.nextTime(context, state.file(app: "", now: now)) }

    static func nextTime(_ context: RulesContext, _ file: WorkoutFile) -> [NextTime] {
        nextTime(coach: coach(context, file), file)
    }

    public static func nextTime(coach: Coach, _ file: WorkoutFile) -> [NextTime] {
        file.exercises.compactMap { record in
            let rules = Program.rules(for: record.slot)
            let wasDone = !record.sets.filter(\.isDone).isEmpty || !record.pain.isEmpty
            if rules.isBonus && !wasDone { return nil }
            let plan = coach.plan(for: record.slot, on: file.day)
            guard let next = plan.prescription, plan.change == nil else {
                let instead = plan.prescription.map { "Do \($0.exercise.inSentence) for now. " } ?? ""
                return NextTime(slot: record.slot, exercise: rules.exercise, weight: nil, isPaused: true, upFrom: nil,
                                reason: instead + (plan.change ?? ""), bigStep: nil)
            }
            let exercise = next.exercise
            guard record.sets.contains(where: { $0.isDone && $0.exercise == exercise })
                    || record.pain.contains(where: { $0.exercise == exercise }) else {
                let other = record.sets.first(where: \.isDone)?.exercise
                return NextTime(slot: record.slot, exercise: exercise, weight: next.weight, isPaused: false, upFrom: nil,
                                reason: other.map { "You did \($0.inSentence) today, so this stays the same." }
                                    ?? "Not done today, so nothing changes.", bigStep: nil)
            }
            let before = record.recommended(exercise)
            let up = next.weight.flatMap { new in before.flatMap { new > $0 ? $0 : nil } }
            let step = next.weight.flatMap { coach.stepUp(from: $0, in: exercise) }
            // No shortcut back up right after pain.
            let hurts = record.pain.contains { $0.exercise == exercise } || next.isComingBackFromPain
            return NextTime(slot: record.slot, exercise: exercise, weight: next.weight, isPaused: false, upFrom: up,
                            reason: next.reason, bigStep: up == nil && !hurts && step?.isBig == true ? step?.weight : nil)
        }
    }
}

/// What the rules make of a workout, worked out once after each change instead of on every redraw.
public struct Verdict: Equatable, Sendable {
    /// Asked right after a machine exercise.
    public internal(set) var machineQuestion: MachineQuestion?
    /// Only once every main set is done.
    public internal(set) var questions: [EndQuestion] = []
    public internal(set) var goingUp: [NextTime] = []

    init(_ session: Session?, now: Date) {
        guard let session else { return }
        machineQuestion = session.machineQuestion(now: now)
        if session.state.phase == .ended && !session.state.isEmpty {
            questions = session.questions(now: now)
            goingUp = session.nextTime(now: now).filter { $0.upFrom != nil }
        }
    }
}

extension SlotPlan {
    /// How an exercise stands, whether it is the plan or the replacement.
    public func prescription(for exercise: Exercise) -> Prescription? {
        [prescription, replacement].compactMap { $0 }.first { $0.exercise == exercise }
    }
}

extension ExerciseRecord {
    /// After switching or stopping, unless the answer is already known or the program fixes what comes next.
    func asksAboutLighterWeight(_ exercise: Exercise) -> Bool {
        let reports = pain.filter { $0.exercise == exercise }
        guard reports.contains(where: { $0.response == .switched || $0.response == .stopped }),
              exercise != .chinUp else { return false }
        let loadsTheBack: [Exercise] = [.squat, .hipExtension, .beltSquat, .hipThrust]
        if loadsTheBack.contains(exercise) && reports.contains(where: { $0.place == .lowerBack }) { return false }
        if exercise.isBodyweight && (hurtAt(exercise) ?? 0) == 0 { return false }
        // Already known from lighter sets.
        return !done(exercise).contains { set in hurtAt(exercise).map { set.weight! < $0 } ?? false }
    }

    public mutating func setAnswer(_ answer: WeightAnswer, for exercise: Exercise) {
        guard let index = changedWeight.firstIndex(where: { $0.exercise == exercise }) else { return }
        changedWeight[index].nextTime = answer
    }

    public mutating func setLighterWeight(_ answer: Pain.PainFree, for exercise: Exercise) {
        guard let index = lighterWeight.firstIndex(where: { $0.exercise == exercise }) else { return }
        lighterWeight[index] = lighterWeight(exercise, answered: answer)
    }
}

extension TrainingLog {
    /// As it was before a workout that started then. Hand-set weights since are kept apart.
    public func context(before started: Stamp) -> RulesContext {
        let earlier = TrainingLog(settings: settings, workouts: workouts.filter { $0.started < started },
                                  changes: changes.filter { $0.at <= started }, base: base)
        return RulesContext(settings: settings, entries: earlier.entries,
                            later: changes.filter { $0.at > started }.map(\.entry), base: base?.coach)
    }

    /// Questions left from a finished workout.
    public func questions(about id: UUID) -> [EndQuestion] {
        self[id].map { Session.questions(context(before: $0.started), $0) } ?? []
    }

    /// What a finished workout means for next time, with everything known now.
    public func nextTime(after id: UUID) -> [NextTime] {
        self[id].map { Session.nextTime(coach: coach, $0) } ?? []
    }
}
