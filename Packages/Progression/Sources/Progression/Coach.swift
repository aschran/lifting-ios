/// Decides what to lift next, following PROGRAM.md.
///
/// Nothing is remembered between uses: the coach replays the whole log each time. So correcting an old
/// set corrects everything after it. A workout still in progress can be the last entry, to see what one
/// finished exercise means for next time. For what to do today, keep the plan made before it started.
public struct Coach: Equatable, Codable, Sendable {
    typealias Key = Settings.Key

    /// Why a slot's original exercise is on hold.
    private enum Hold: Equatable, Codable {
        /// No weight was pain-free. Ends after two calm turns.
        case untilSettled(calmTurns: Int)
        /// Bodyweight was too hard. Ends when the original is done again.
        case tooHard
        /// It kept hurting. Ends when the original is done again.
        case dropped
    }

    private struct SetOff: Equatable, Codable {
        var began: CalendarDay
        var workout: CalendarDay
    }

    private struct BackPain: Equatable, Codable {
        /// Workouts in a row with no back pain, while it lasts. `nil` when it is over.
        var calmWorkouts: Int?
        /// The latest time each exercise set it off, and the workout that did.
        var setOff: [Exercise: SetOff] = [:]
        var returns: [Exercise: CalendarDay] = [:]
        /// When it began during squats, the day of those squats. If it still hurts after that workout, the
        /// four weeks start.
        var beganDuringSquats: CalendarDay?
        var replacedForGood: [Exercise] = []

        var isActive: Bool { calmWorkouts != nil }
    }

    private static let loadsTheBack: [Exercise] = [.squat, .hipExtension]
    private static let backPainWindow = 2
    private static let daysOffAfterBackPain = 28
    private static let sixMonths = 183
    private static let fewerSetsFor = 14
    /// Losing reps longer ago than this no longer counts as slipping now.
    private static let recently = 21

    private var settings: Settings
    private var weights: [Exercise: Weights]
    private var tracks: [Key: Track] = [:]
    private var holds: [Slot: Hold] = [:]
    /// Slots whose replacement hurts too, with calm turns since.
    private var replacementHurts: [Slot: Int] = [:]
    private var back = BackPain()
    private var lastDone: [Exercise: CalendarDay] = [:]
    /// The latest days squats and hip extensions were done, for back pain reported later.
    private var backLoaded: [Exercise: [CalendarDay]] = [:]
    /// The weight of the last squats, for back pain later.
    private var lastSquat: Double?
    private var fewerSetsUntil: CalendarDay?

    /// The workout that comes next.
    public private(set) var nextLetter = Letter.a

    /// - Parameter log: everything so far. Entries on the same day must be in the order they happened.
    public init(settings: Settings, log: [LogEntry]) {
        self.settings = settings
        weights = Self.realWeights(Dictionary(uniqueKeysWithValues: Exercise.allCases.map {
            ($0, settings.weights[$0] ?? $0.usualWeights)
        }), log)
        for rules in Program.slots {
            for exercise in [rules.exercise, rules.replacement].compactMap({ $0 }) {
                let key = Key(rules.slot, exercise)
                tracks[key] = Self.newTrack(key, settings)
            }
        }
        replay(log)
    }

    private static func newTrack(_ key: Key, _ settings: Settings) -> Track {
        let start = settings.startingWeights[key] ?? (key.exercise == .hipExtension ? 0 : nil)
        var track = Track(weight: start, reason: start == nil ? "No weight yet." : "Starting weight.")
        if key.exercise == .hipExtension {
            track.slowStart = 3
            track.reason = "Bodyweight for the first three workouts, however easy."
        }
        return track
    }

    /// Ready for a changed program. Exercises with other sets, reps or reps to leave restart their counts,
    /// because good workouts under the old range don't earn an increase under the new one. They keep their
    /// weight and pain history. New exercises start from the beginning.
    public func movingToNewProgram(changed: Set<Slot>) -> Coach {
        var copy = self
        for exercise in Exercise.allCases where copy.weights[exercise] == nil {
            copy.weights[exercise] = settings.weights[exercise] ?? exercise.usualWeights
        }
        for rules in Program.slots {
            for exercise in [rules.exercise, rules.replacement].compactMap({ $0 }) {
                let key = Key(rules.slot, exercise)
                if copy.tracks[key] == nil { copy.tracks[key] = Self.newTrack(key, settings) }
                guard changed.contains(rules.slot) else { continue }
                copy.tracks[key]!.restartCount()
                copy.tracks[key]!.nextWeightQuestion = nil
                copy.tracks[key]!.lastReps = []
                copy.tracks[key]!.declines = 0
            }
        }
        return copy
    }

    /// Goes on from an earlier result, without judging what led to it again. Used when the program changes,
    /// so that new rules only apply to new workouts.
    public init(continuing earlier: Coach, log: [LogEntry]) {
        self = earlier
        weights = Self.realWeights(earlier.weights, log)
        replay(log)
    }

    /// Personal settings that arrive after the first workouts. They count from now on, and starting weights
    /// only where there is no weight yet.
    public func adopting(_ new: Settings) -> Coach {
        var copy = self
        copy.settings = new
        for (key, weight) in new.startingWeights where copy.tracks[key]?.weight == nil && lastDone[key.exercise] == nil {
            copy.tracks[key]?.move(to: weight, "Starting weight.")
        }
        for (exercise, weights) in new.weights where lastDone[exercise] == nil { copy.weights[exercise] = weights }
        return copy
    }

    private mutating func replay(_ log: [LogEntry]) {
        let inOrder = log.enumerated().sorted { ($0.element.day, $0.offset) < ($1.element.day, $1.offset) }
        for (_, entry) in inOrder { apply(entry) }
    }

    // MARK: - Plans

    /// - Parameter letter: the next workout in order, unless another is chosen.
    public func plan(on day: CalendarDay, letter: Letter? = nil) -> WorkoutPlan {
        let letter = letter ?? nextLetter
        return WorkoutPlan(
            letter: letter,
            slots: Program.slots(on: letter).map { plan(for: $0.slot, on: day) },
            asksAboutBack: back.isActive,
            slipping: slipping(on: day)
        )
    }

    public func plan(for slot: Slot, on day: CalendarDay) -> SlotPlan {
        let rules = Program.rules(for: slot)
        let replacement = replacementHurts[slot] == nil
            ? rules.replacement.map { prescription(slot, $0, on: day) } : nil
        guard let (why, returns) = absence(of: rules, on: day) else {
            return SlotPlan(slot: slot, prescription: prescription(slot, rules.exercise, on: day),
                            replacement: replacement, change: nil, returns: nil)
        }
        if replacementHurts[slot] != nil {
            return SlotPlan(slot: slot, prescription: nil, replacement: nil,
                            change: why + " Skip it for now, because the replacement hurt too.", returns: returns)
        }
        return SlotPlan(slot: slot, prescription: replacement, replacement: nil, change: why, returns: returns)
    }

    /// What to do right away when something hurts during a workout.
    public static func advice(onPainIn exercise: Exercise, slot: Slot, place: Pain.Place) -> String {
        let replacement = Program.rules(for: slot).replacement
        if exercise == .squat && place == .lowerBack {
            return "Stop squatting. Do belt squats today, if they don't hurt."
        }
        let then = if let replacement, replacement != exercise {
            "switch to \(replacement.name.lowercasedFirst) for today"
        } else {
            "stop this exercise for today"
        }
        return "Go lighter or shorten the range. If it still hurts, \(then)."
    }

    /// The weight an exercise stands at, even while something else is done instead or time off makes today
    /// lighter. `nil` until found.
    public func savedWeight(_ slot: Slot, _ exercise: Exercise) -> Double? { tracks[Key(slot, exercise)]?.weight }

    /// Whether the replacement is used because bodyweight was too hard, until a weight is set by hand.
    public func isTooHard(_ slot: Slot) -> Bool { holds[slot] == .tooHard }

    /// The next weight up from `weight`, as far as is known, and whether that is a big step.
    public func stepUp(from weight: Double, in exercise: Exercise) -> (weight: Double, isBig: Bool)? {
        let weights = weights(exercise)
        return weights.next(above: weight).map { ($0, !exercise.isBodyweight && weights.stepIsBig(from: weight)) }
    }

    /// Why the original isn't used on `day`, and when it can return. `nil` when it is used.
    private func absence(of rules: SlotRules, on day: CalendarDay) -> (String, CalendarDay?)? {
        let exercise = rules.exercise
        let name = exercise.name
        if Self.loadsTheBack.contains(exercise) {
            if back.replacedForGood.contains(exercise) {
                return ("\(name): replaced for good, after setting off back pain twice within six months.", nil)
            }
            let returns = back.returns[exercise].flatMap { $0 > day ? $0 : nil }
            if back.isActive {
                return ("\(name): on hold until two workouts in a row with no back pain.", returns)
            }
            if let returns {
                return ("\(name): on hold for at least four weeks after back pain.", returns)
            }
        }
        switch holds[rules.slot] {
        case nil: return nil
        case .untilSettled:
            return ("\(name): on hold until two pain-free workouts in a row.", nil)
        case .tooHard: return ("\(name): bodyweight was too hard twice in a row.", nil)
        case .dropped: return ("\(name): dropped, because it hurt again.", nil)
        }
    }

    /// The known or usual weights, corrected by the log. Any weight that was lifted is real, except on days
    /// marked "today only", which may have been at another gym.
    private static func realWeights(_ start: [Exercise: Weights], _ log: [LogEntry]) -> [Exercise: Weights] {
        var weights = start
        for case .weightCorrected(_, let exercise, let guess, let real) in log {
            weights[exercise]!.correct(guess, to: real)
        }
        for entry in log {
            switch entry {
            case .workout(let workout):
                // A mistyped weight that was corrected isn't real. The right one isn't added either, because
                // correcting an old set must not move a newer weight.
                for set in workout.sets where set.correctedWeight == nil && !workout.handChanges.contains(where: {
                    $0.slot == set.slot && $0.exercise == set.exercise && $0.scope == .todayOnly
                }) {
                    weights[set.exercise]!.add(set.weight)
                }
            case .weightSet(_, _, let exercise, let weight): weights[exercise]!.add(weight)
            default: break
            }
        }
        return weights
    }

    /// Whether back pain keeps squats or hip extensions away on `day`.
    private func isAwayForBack(_ exercise: Exercise, on day: CalendarDay) -> Bool {
        Self.loadsTheBack.contains(exercise)
            && (back.isActive || back.replacedForGood.contains(exercise)
                || back.returns[exercise].map { $0 > day } ?? false)
    }

    private func weights(_ exercise: Exercise) -> Weights { weights[exercise]! }

    private func gentleStart(_ slot: Slot, _ exercise: Exercise) -> Settings.GentleStart? {
        guard let gentle = settings.gentleStarts[slot], exercise == Program.rules(for: slot).exercise,
              tracks[Key(slot, exercise)]!.workouts < gentle.workouts else { return nil }
        return gentle
    }

    /// Days since the exercise was last done in any slot, or its weight was last set by hand.
    private func gap(_ key: Key, on day: CalendarDay) -> Int? {
        if tracks[key]!.ignoresTimeOff { return nil }
        return [lastDone[key.exercise], tracks[key]!.setByHand].compactMap { $0 }.max().map { day - $0 }
    }

    /// After more than 8 weeks off, hip extensions repeat their slow start.
    private func currentTrack(_ key: Key, on day: CalendarDay) -> Track {
        var track = tracks[key]!
        if key.exercise == .hipExtension, !track.isComingBack, let gap = gap(key, on: day), gap > Judge.findAgainAfter {
            restartHipExtensions(&track, "Start again with bodyweight after more than 8 weeks off.")
        }
        return track
    }

    private func prescription(_ slot: Slot, _ exercise: Exercise, on day: CalendarDay) -> Prescription {
        let key = Key(slot, exercise)
        let rules = Program.rules(for: slot)
        let track = currentTrack(key, on: day)
        var target: Prescription.Target
        var reason = track.reason
        let gap = track.ignoresTimeOff ? 0 : gap(key, on: day) ?? 0

        if let weight = track.weight {
            target = .weight(weight)
            // Pain rules override the time-off rules.
            if !track.isComingBack {
                if gap > Judge.findAgainAfter {
                    target = .find(old: weight)
                    reason = "More than 8 weeks off, so find the weight again. It was \(exercise.describe(weight))."
                } else if gap > Judge.comebackAfter {
                    let lighter = weights(exercise).about(0.9, of: weight)
                    target = .weight(lighter)
                    reason = lighter < weight
                        ? "A lighter workout after more than 3 weeks off. Then back to \(exercise.describe(weight))."
                        : "More than 3 weeks off, so this workout won't count toward going up."
                }
            }
        } else {
            target = .find(old: nil)
            reason += " Start light and add weight until a set ends in the range with the intended reps left."
        }

        let gentle = gentleStart(slot, exercise)
        var sets = gentle?.sets ?? rules.sets
        if let gentle {
            reason += " Gentle start: \(gentle.workouts - track.workouts) more with fewer sets and more reps left."
        }
        if sets == 4, let until = fewerSetsUntil, day < until {
            sets = 3
            reason += " No fourth set until \(until)."
        }
        let isFinding = if case .find = target { true } else { false }
        let warmUps = if case .weight(let weight) = target {
            Program.warmUps(for: exercise, at: weight, using: weights(exercise))
        } else {
            [Program.WarmUp]()
        }
        let alone = slot == .triceps && absence(of: Program.rules(for: .curl), on: day) != nil
        return Prescription(
            exercise: exercise, target: target, sets: sets, bonusSets: rules.bonusSets,
            reps: rules.reps(for: exercise), repsLeft: gentle?.repsLeft ?? rules.repsLeft,
            rest: alone ? Program.tricepsRestAlone : rules.rest, warmUps: warmUps,
            lastTried: isFinding ? track.tried : nil, lastHurt: isFinding ? track.hurtWhileFinding : nil, nextWeightQuestion: isFinding ? nil : track.nextWeightQuestion,
            isComingBackFromPain: track.isComingBackFromPain, reason: reason
        )
    }

    private func slipping(on day: CalendarDay) -> [Exercise] {
        if let until = fewerSetsUntil, day < until { return [] }
        let exercises = Set(tracks.filter { _, track in
            track.declines >= 2 && track.lastDecline.map { day - $0 <= Self.recently } ?? false
        }.map(\.key.exercise))
        return exercises.count >= 4 ? Exercise.allCases.filter(exercises.contains) : []
    }

    // MARK: - Replaying the log

    private mutating func apply(_ entry: LogEntry) {
        switch entry {
        case .workout(let workout):
            apply(workout)
        case .backPain(let began, _):
            backHurt(on: began, during: nil)
        case .weightSet(let day, let slot, let exercise, let weight):
            let key = Key(slot, exercise)
            guard tracks[key] != nil else { return }
            // The only way back once bodyweight was too hard.
            if exercise == Program.rules(for: slot).exercise, holds[slot] == .tooHard {
                holds[slot] = nil
                if exercise == .hipExtension && weight == 0 {
                    restartHipExtensions(&tracks[key]!, "Bodyweight for the first three workouts, however easy.")
                }
            }
            tracks[key]!.choose(weight, for: exercise, "You set the weight to \(exercise.describe(weight)).")
            tracks[key]!.finishComingBackIfReady()
            tracks[key]!.setByHand = day
            tracks[key]!.nextWeightQuestion = nil
            if tracks[key]!.slowStart != nil && weight > 0 { tracks[key]!.slowStart = 0 }
        case .weightCorrected(_, let exercise, let guess, let real):
            // The list of weights was already corrected for the whole log. This is for a starting weight.
            guard guess != real else { return }
            for key in tracks.keys where key.exercise == exercise {
                if tracks[key]!.weight == guess {
                    tracks[key]!.move(to: real, "\(exercise.describe(real)) is the nearest real weight.")
                    tracks[key]!.wentUpFrom = nil
                }
                if tracks[key]!.old == guess {
                    tracks[key]!.normalAt! *= real / guess
                    tracks[key]!.old = real
                }
            }
        case .fourthSetsAnswer(let day, let skip):
            if skip { fewerSetsUntil = day + Self.fewerSetsFor }
            for key in tracks.keys { tracks[key]!.declines = 0 }
        }
    }

    private mutating func apply(_ workout: Workout) {
        let day = workout.day
        if workout.backHurts == true { backHurt(on: day, during: nil) }
        let wasActive = back.isActive

        var done: [Key] = []
        for key in workout.sets.map({ Key($0.slot, $0.exercise) }) + workout.pains.map({ Key($0.slot, $0.exercise) })
        where !done.contains(key) && tracks[key] != nil {
            done.append(key)
        }
        for key in done {
            let before = tracks[key]!
            // A weight set by hand before the first workout back says nothing about the other day's.
            let wasLongOff = lastDone[key.exercise].map { day - $0 > Judge.findAgainAfter } ?? false
            let wasSetByHand = before.setByHand.map { set in lastDone[key.exercise].map { set > $0 } ?? false } ?? false
            apply(workout, to: key)
            if wasLongOff { findOtherDaysAgain(after: key, from: before.isComingBack || wasSetByHand ? nil : before.weight, on: day) }
        }
        lastSquat = workout.sets.filter { $0.exercise == .squat }.map(\.weight).max() ?? lastSquat
        for rules in Program.slots(on: workout.letter) {
            countCalmTurn(rules, workout, done)
            if let other = Self.otherBenchDay(rules.slot) {
                holds[other] = holds[rules.slot]
                replacementHurts[other] = replacementHurts[rules.slot]
            }
        }
        for key in done {
            lastDone[key.exercise] = day
            if Self.loadsTheBack.contains(key.exercise) {
                backLoaded[key.exercise] = Array(((backLoaded[key.exercise] ?? []).filter { $0 != day } + [day]).suffix(8))
            }
        }

        let backPains = workout.pains.filter { $0.place == .lowerBack }
        // Squats that hurt explain other back pain in the same workout.
        if backPains.contains(where: { $0.exercise == .squat }) {
            backHurt(on: day, during: .squat)
        } else {
            for pain in backPains { backHurt(on: day, during: pain.exercise) }
        }
        // During back pain, replacements are used only if they don't hurt.
        if back.isActive {
            for pain in workout.pains where pain.exercise == .beltSquat || pain.exercise == .hipThrust {
                let slots = pain.place == .lowerBack
                    ? Program.slots.filter { $0.replacement == pain.exercise }.map(\.slot) : [pain.slot]
                for slot in slots { replacementHurts[slot] = 0 }
            }
        }
        if wasActive, backPains.isEmpty, workout.backHurts == false {
            back.calmWorkouts! += 1
            if back.calmWorkouts! >= 2 {
                back.calmWorkouts = nil
                back.beganDuringSquats = nil
                // Belt squats return to the ordinary pain rules. Hip thrusts stay conditional on no pain.
                replacementHurts[.squat] = nil
            }
        } else if wasActive, workout.backHurts == true {
            back.calmWorkouts = 0
        }
        nextLetter = workout.letter.next
    }

    private mutating func apply(_ workout: Workout, to key: Key) {
        let rules = Program.rules(for: key.slot)
        let sets = workout.sets.filter { $0.slot == key.slot && $0.exercise == key.exercise }
        let pains = workout.pains.filter { $0.slot == key.slot && $0.exercise == key.exercise }
        let isOriginal = key.exercise == rules.exercise
        tracks[key] = currentTrack(key, on: workout.day)

        if !pains.isEmpty {
            hurt(key, pains: pains, liftedWeight: sets.map(\.weight).max(), on: workout.day)
            // A lighter weight chosen by hand is a limit.
            let choseWeight = workout.handChanges.contains {
                $0.slot == key.slot && $0.exercise == key.exercise && $0.scope == .fromNowOn
            }
            if choseWeight, let chosen = sets.last?.weight, let next = tracks[key]!.weight, chosen < next {
                let old = tracks[key]!.old ?? next
                tracks[key]!.startComingBack(at: chosen, old: old, normalAt: tracks[key]!.normalAt ?? old,
                                             "You changed the weight to \(key.exercise.describe(chosen)).")
            }
            shareBenchPain(from: key, nothingHelped: pains.contains { $0.painFree == .none })
        } else {
            if isOriginal {
                // Doing the original without pain ends any hold on it.
                holds[key.slot] = nil
                replacementHurts[key.slot] = nil
            }
            let gentle = gentleStart(key.slot, key.exercise)
            // In the two weeks without fourth sets, three are planned.
            let isShort = fewerSetsUntil.map { workout.day < $0 && $0 - workout.day <= Self.fewerSetsFor } ?? false
            let normalSets = gentle?.sets ?? (rules.sets == 4 && isShort ? 3 : rules.sets)
            let judge = Judge(
                rules: rules, exercise: key.exercise, weights: weights(key.exercise),
                day: workout.day, allSets: sets, normalSets: normalSets,
                intendedLeft: gentle?.repsLeft ?? rules.repsLeft,
                isGentle: gentle != nil,
                scope: workout.handChanges.last { $0.slot == key.slot && $0.exercise == key.exercise }?.scope,
                gap: gap(key, on: workout.day),
                cameTooLate: cameTooLate(key.slot, normalSets: normalSets, in: workout)
            )
            judge.apply(to: &tracks[key]!)
            tracks[key]!.hurtLastTime = false
            if key.exercise.isBodyweight && tracks[key]!.tooHeavy >= 2 {
                holds[key.slot] = .tooHard
                tracks[key]!.restartCount()
            }
        }
        if !sets.isEmpty {
            tracks[key]!.workouts += 1
            if pains.isEmpty { tracks[key]!.ignoresTimeOff = false }
        }
    }

    /// Whether an exercise that should follow this one was started before this one's last normal set.
    private func cameTooLate(_ slot: Slot, normalSets: Int, in workout: Workout) -> Bool {
        let positions = workout.sets.indices.filter { workout.sets[$0].slot == slot }.prefix(normalSets)
        guard let last = positions.last else { return false }
        let later = Program.fixedOrders.filter { $0.first == slot }.map(\.then)
        return workout.sets[..<last].contains { later.contains($0.slot) }
    }

    // MARK: - Pain

    private mutating func hurt(_ key: Key, pains: [Pain], liftedWeight: Double?, on day: CalendarDay) {
        let rules = Program.rules(for: key.slot)
        let isOriginal = key.exercise == rules.exercise
        let weights = self.weights(key.exercise)
        let say = key.exercise.describe
        // Pain in a warm-up counts at the weight planned for the day.
        let usedWeight = liftedWeight ?? prescription(key.slot, key.exercise, on: day).weight
        var track = tracks[key]!
        defer { tracks[key] = track }
        // The weight had to be found again, and nothing was lifted, so it still does.
        if usedWeight == nil { track.weight = nil }

        let used = ([usedWeight, track.weight, liftedWeight == nil ? track.wentUpFrom : nil] + pains.map(\.hurtAt))
            .compactMap { $0 }.min()
        // A raise that was planned but not lifted isn't an old weight.
        let planned = track.weight.map { weight in (liftedWeight ?? 0) < weight ? track.wentUpFrom ?? weight : weight }
        let old = track.old ?? planned ?? usedWeight
        let isBack = pains.contains { $0.place == .lowerBack }
        let hurtBefore = track.pains > 0
        let hurtLastTime = track.hurtLastTime
        track.nextWeightQuestion = nil
        track.pains += 1
        track.hurtLastTime = true
        track.restartCount()

        // The most cautious answer wins if there are several.
        let answers = pains.map(\.painFree)
        let painFree = answers.compactMap { if case .weight(let weight) = $0 { weight } else { nil } }
            .filter { lighter in (pains.compactMap(\.hurtAt).min() ?? usedWeight).map { lighter < $0 } ?? true }.min()

        // While hip thrusts stand in after back pain, they are done only if pain-free.
        if !isOriginal {
            let onlyIfPainFree = rules.exercise == .hipExtension && !back.replacedForGood.contains(.hipExtension)
                && isAwayForBack(.hipExtension, on: day)
            let inUse = holds[key.slot] != nil || isAwayForBack(rules.exercise, on: day)
            if onlyIfPainFree || inUse && answers.contains(.none) { replacementHurts[key.slot] = 0 }
        }

        let repeated = isOriginal ? settings.repeatedPain[key.slot] : nil
        if repeated == .drop && hurtBefore {
            holds[key.slot] = .dropped
        }
        if isBack && key.exercise == .hipExtension {
            returnToHipExtensions(&track)
            return
        }
        guard let used, let old else {
            if pains.contains(where: { $0.painFree == .none }) && isOriginal { hold(key.slot) }
            if let used {
                track.tried = weights.atLeast5PercentLighter(than: used) ?? used
                track.hurtWhileFinding = used
            }
            track.reason = "It hurt last time, so start very light."
            return
        }

        if isBack && key.exercise == .squat {
            let nothingLighter = painFree == nil && weights.next(below: used) == nil
            if answers.contains(.none) || nothingLighter { hold(key.slot) }
            returnToSquats(&track, old: old, hurtAt: used,
                           painFree: answers.contains(.none) ? weights.about(0.5, of: old) : painFree)
            return
        }
        if case .restart(let start) = repeated, hurtLastTime {
            hold(key.slot)
            track.startComingBack(at: min(start, used), old: old, normalAt: old,
                                  "Restart at \(say(start)) after pain two workouts in a row.")
            return
        }

        if case .restart(let start) = repeated, !answers.contains(.none) {
            track.startComingBack(at: min(start, used, painFree ?? used), old: old, normalAt: old,
                                  "Restart lighter, because it hurt last time. Up after each pain-free workout.")
            return
        }

        let lighter = key.exercise.isBodyweight
            ? weights.next(below: used) : weights.atLeast5PercentLighter(than: used)
        if answers.contains(.none) || painFree == nil && lighter == nil {
            let isChinUp = key.exercise == .chinUp
            // Never the weight that just hurt.
            let half = isChinUp ? 0 : min(weights.about(0.5, of: old), lighter ?? used)
            if isOriginal { hold(key.slot) }
            track.startComingBack(at: min(half, used), old: old, normalAt: old,
                                  "Try again at \(isChinUp ? "bodyweight" : "about half the old weight"), "
                                      + "because no weight was pain-free.")
            return
        }
        let start: Double
        let why: String
        if key.exercise == .chinUp, used > 0 {
            start = 0
            why = "Back to bodyweight, because it hurt last time. Up one step after each pain-free workout."
        } else if let painFree {
            start = min(painFree, old)
            why = "\(say(start)) didn't hurt last time. Up after each pain-free workout."
        } else {
            start = lighter ?? used
            why = "Lighter, because it hurt last time. Up after each pain-free workout."
        }
        track.startComingBack(at: start, old: old, normalAt: old, why)
    }

    private static func otherBenchDay(_ slot: Slot) -> Slot? {
        switch slot {
        case .benchB: .benchD
        case .benchD: .benchB
        default: nil
        }
    }

    /// After more than 8 weeks off, doing an exercise on one day doesn't make another day's old weight right, so
    /// that is found again too: bench on B and D, and replacements used on two days. It starts from the same
    /// share of its old weight.
    /// - Parameter old: the weight before, or `nil` if it can't be compared.
    private mutating func findOtherDaysAgain(after key: Key, from old: Double?, on day: CalendarDay) {
        for other in tracks.keys where other.exercise == key.exercise && other.slot != key.slot {
            guard var track = tracks[other], !track.isComingBack, let weight = track.weight,
                  (gap(other, on: day) ?? 0) > Judge.findAgainAfter else { continue }
            let share = tracks[key]!.weight.flatMap { new in old.map { min(1, new / $0) } } ?? 0.7
            track.move(to: nil, "More than 8 weeks off, so find the weight again. It was \(key.exercise.describe(weight)).")
            track.tried = share < 1 ? weights(key.exercise).about(share, of: weight) : weight
            tracks[other] = track
        }
    }

    /// For pain, both bench days are one exercise. The other day keeps its own weight, but goes no heavier
    /// than this day's next weight. Holds are shared after each workout.
    private mutating func shareBenchPain(from key: Key, nothingHelped: Bool) {
        guard let other = Self.otherBenchDay(key.slot) else { return }
        var track = tracks[Key(other, key.exercise)]!
        defer { tracks[Key(other, key.exercise)] = track }
        track.restartCount()
        track.nextWeightQuestion = nil
        guard let limit = tracks[key]!.weight, let weight = track.weight else { return }
        let old = track.old ?? track.wentUpFrom ?? weight
        var next = min(weight, old, limit)
        if nothingHelped { next = min(next, weights(key.exercise).about(0.5, of: old)) }
        guard next < weight else { return }
        track.startComingBack(at: next, old: old, normalAt: old,
                              "Lighter, because it hurt on the other bench day. Up after each pain-free workout.")
    }

    private mutating func hold(_ slot: Slot) {
        if holds[slot] == .dropped { return }
        holds[slot] = .untilSettled(calmTurns: 0)
        replacementHurts[slot] = nil
    }

    /// About 25% lighter than what hurt, and never heavier than what was already planned or pain-free.
    /// Without `hurtAt`, it is about 25% lighter than the weight last squatted, however long ago that was.
    private func returnToSquats(_ track: inout Track, old: Double, hurtAt: Double? = nil, painFree: Double? = nil) {
        let limits = [hurtAt == nil ? track.weight : nil, painFree].compactMap { $0 }
        let start = limits.reduce(weights(.squat).about(0.75, of: min(old, hurtAt ?? lastSquat ?? old)), min)
        track.startComingBack(at: start, old: old, normalAt: old * 0.9,
                              "About 25% lighter after back pain. Up one step after each pain-free workout.")
        track.climbsOneStepAtATime = track.isComingBack
    }

    private func returnToHipExtensions(_ track: inout Track) {
        restartHipExtensions(&track, "Start again with bodyweight after back pain.")
        track.slowStartIsAfterPain = true
    }

    private func restartHipExtensions(_ track: inout Track, _ why: String) {
        track.move(to: 0, why)
        track.old = nil
        track.normalAt = nil
        track.slowStart = 3
        track.slowStartIsAfterPain = false
        track.ignoresTimeOff = true
    }

    /// Two turns in a row without pain end a hold. Without a replacement, a turn is a workout where the
    /// exercise was skipped.
    private mutating func countCalmTurn(_ rules: SlotRules, _ workout: Workout, _ done: [Key]) {
        let slot = rules.slot
        if workout.pains.contains(where: { $0.slot == slot }) {
            if case .untilSettled = holds[slot] { holds[slot] = .untilSettled(calmTurns: 0) }
            return
        }
        let didReplacement = done.contains { $0.slot == slot && $0.exercise != rules.exercise }
        let hasReplacement = rules.replacement != nil && replacementHurts[slot] == nil
        guard didReplacement || !hasReplacement else { return }

        if case .untilSettled(let turns) = holds[slot] {
            holds[slot] = turns + 1 >= 2 ? nil : .untilSettled(calmTurns: turns + 1)
        }
        let returnsLater = isAwayForBack(rules.exercise, on: workout.day)
            && !back.replacedForGood.contains(rules.exercise)
        if let turns = replacementHurts[slot], !returnsLater {
            replacementHurts[slot] = turns + 1 >= 2 ? nil : turns + 1
        }
    }

    /// - Parameter exercise: what was being done. `nil` outside a workout, or for the answer at its start.
    private mutating func backHurt(on day: CalendarDay, during exercise: Exercise?) {
        func isRecent(_ date: CalendarDay) -> Bool { (0...Self.backPainWindow).contains(day - date) }

        let wasActive = back.isActive
        back.calmWorkouts = 0
        if exercise == .squat {
            back.beganDuringSquats = day
        } else if let squats = back.beganDuringSquats, isRecent(squats) {
            back.beganDuringSquats = nil
            startFourWeeks(for: .squat, from: day)
        }
        if wasActive { return }

        for cause in Self.loadsTheBack where cause != .squat || exercise != .squat {
            if lastLoaded(cause, by: day).map(isRecent) ?? false { startFourWeeks(for: cause, from: day) }
        }
        let squat = Key(.squat, .squat), hip = Key(.hipExtension, .hipExtension)
        // A raise that hasn't been tried yet isn't an old weight.
        if let old = tracks[squat]!.old ?? tracks[squat]!.wentUpFrom ?? tracks[squat]!.weight {
            returnToSquats(&tracks[squat]!, old: old)
        }
        returnToHipExtensions(&tracks[hip]!)
    }

    private func lastLoaded(_ exercise: Exercise, by day: CalendarDay) -> CalendarDay? {
        backLoaded[exercise]?.last { $0 <= day }
    }

    private mutating func startFourWeeks(for cause: Exercise, from day: CalendarDay) {
        let workout = lastLoaded(cause, by: day) ?? day
        // Pain that comes back after the same workout is still the first time.
        if let last = back.setOff[cause], last.workout != workout, day - last.began <= Self.sixMonths {
            if !back.replacedForGood.contains(cause) { back.replacedForGood.append(cause) }
        }
        back.setOff[cause] = SetOff(began: day, workout: workout)
        back.returns[cause] = day + Self.daysOffAfterBackPain
    }
}

extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}
