/// Applies the "Changing the weight" rules to one pain-free workout of one exercise.
struct Judge {
    let rules: SlotRules
    let exercise: Exercise
    let weights: Weights
    let day: CalendarDay
    /// Every set done, in order.
    let allSets: [LoggedSet]
    let normalSets: Int
    let intendedLeft: Int
    let isGentle: Bool
    let scope: HandChange.Scope?
    /// Days since this exercise was last done, on any day of the program.
    let gap: Int?
    /// Another exercise that should have come later was started first.
    let cameTooLate: Bool

    /// Bonus sets are left out.
    private var sets: ArraySlice<LoggedSet> { allSets.prefix(normalSets) }
    /// Sets needed for the workout to count: 2 of 3, or 3 of 4.
    private var needed: Int { min(normalSets, max(2, normalSets - 1)) }

    static let comebackAfter = 21
    static let findAgainAfter = 56

    private var bottom: Int { rules.reps(for: exercise).lowerBound }
    private var top: Int { rules.reps(for: exercise).upperBound }
    private func say(_ weight: Double) -> String { exercise.describe(weight) }

    func apply(to track: inout Track) {
        guard let last = sets.last else { return }
        track.nextWeightQuestion = nil
        let oneWeight = sets.allSatisfy { $0.weight == last.weight }

        let longOff = (gap ?? 0) > Self.findAgainAfter && !track.isComingBack

        if scope == .todayOnly {
            // Going lighter partway doesn't hide that the planned weight was too heavy.
            if !track.isComingBack && tooHeavyDespiteStopping(&track) { return }
            if !oneWeight && !track.isComingBack && !longOff {
                track.reason = "No change. Last time didn't count because the weight changed partway through."
                return
            }
            track.restartCount()
            if longOff { track.weight = nil }
            track.reason = track.weight.map { "Back to \(say($0)). Last time's weight was for that day only." }
                ?? "Last time's weight was for that day only."
            return
        }
        let isFinding = (track.weight == nil || longOff) && !track.isComingBack
        let chosen = allSets.last!.weight
        let alwaysChosen = allSets.allSatisfy { $0.weight == chosen }

        // Changing the weight is part of finding one, so that isn't a choice.
        if scope == .fromNowOn && (alwaysChosen || !isFinding) {
            track.choose(chosen, for: exercise, "You changed the weight to \(say(chosen)).")
            track.finishComingBackIfReady()
            if !alwaysChosen || track.isComingBack { return }
        } else if track.isComingBack {
            if let old = track.old, oneWeight, last.weight >= old {
                track.choose(last.weight, for: exercise, "You changed the weight to \(say(last.weight)).")
                track.finishComingBackIfReady()
            } else {
                stepBack(&track, oneWeight: oneWeight)
                return
            }
        } else if isFinding {
            guard let found = foundWeight else {
                let tooHard = exercise.isBodyweight && allSets.allSatisfy { $0.weight == 0 && $0.reps < bottom }
                let times = tooHard ? track.tooHeavy + 1 : 0
                track.weight = nil
                track.restartCount()
                track.tooHeavy = times
                let wasHeavy = allSets.last!.reps < bottom || (allSets.last!.repsLeft ?? intendedLeft) < intendedLeft
                track.hurtWhileFinding = nil
                if let next = wasTooEasy(allSets.last!) {
                    track.tried = next
                    track.reason = "\(say(chosen)) was still easy last time, so go on from \(say(next))."
                    return
                }
                track.tried = wasHeavy ? weights.about(0.9, of: chosen) : chosen
                track.reason = "No set showed the right weight yet: at least \(bottom) reps with \(intendedLeft) left."
                return
            }
            track.move(to: found, "This is the weight you found last time.")
            track.wentUpFrom = nil
            if !allSets.allSatisfy({ $0.weight == found }) { return }
        } else if !oneWeight {
            if tooHeavyDespiteStopping(&track) { return }
            track.reason = "No change. Last time didn't count because the weight changed partway through."
            return
        } else if (gap ?? 0) > Self.comebackAfter, let weight = track.weight,
                  last.weight < weight || (last.weight == weight && weights.next(below: weight) == nil) {
            track.restartCount()
            track.reason = "Back to \(say(weight)) after a lighter workout."
            return
        }

        // The weight really used wins: it was changed by hand, or an older set was corrected later.
        track.choose(last.weight, for: exercise, "You changed the weight to \(say(last.weight)).")
        if let left = track.slowStart {
            if left > 0 && last.weight > 0 { track.slowStart = 0 }
            if slowStart(&track) { return }
        }
        judge(&track)
    }

    /// Up after each pain-free workout, however many reps were done.
    private func stepBack(_ track: inout Track, oneWeight: Bool) {
        guard let old = track.old else { return }
        let used = oneWeight ? allSets[0].weight : track.weight ?? allSets[0].weight
        var step = weights.next(above: used) ?? used
        if !exercise.isBodyweight && !track.climbsOneStepAtATime && used < old * 0.9 - 0.001 {
            step = max(step, weights.closest(to: used * 1.1))
        }
        let next = min(step, old)
        track.move(to: used, "")
        track.wentUpFrom = nil
        track.move(to: next, bigStep: !exercise.isBodyweight && next > used * 1.05 + 0.001,
                   "Up to \(say(next)) after a pain-free workout, on the way back to \(say(old)).")
        track.finishComingBackIfReady()
        if !track.isComingBack {
            track.reason = "Up to \(say(next)) after a pain-free workout. Normal rules apply from here."
        }
    }

    /// The heaviest weight that gave a set in the range with the intended reps left, unless it was far too easy.
    private var foundWeight: Double? {
        let fitting = allSets.filter(fits)
        // The last set at the heaviest weight says most.
        guard let best = fitting.map(\.weight).max(), let last = fitting.last(where: { $0.weight == best }) else { return nil }
        return wasTooEasy(last) == nil ? best : nil
    }

    private func fits(_ set: LoggedSet) -> Bool { (bottom...top).contains(set.reps) && (set.repsLeft ?? -1) >= intendedLeft }

    /// The top of the range with 4 or more left, so the exercise only ran out of sets. While easing in, that many
    /// left is normal.
    /// - Returns: the next weight up, or `nil` if it wasn't too easy or there is nothing heavier.
    private func wasTooEasy(_ set: LoggedSet) -> Double? {
        guard set.reps >= top, (set.repsLeft ?? 0) >= 4, intendedLeft <= 2 else { return nil }
        return weights.next(above: set.weight)
    }

    /// - Returns: whether the slow start decided this workout.
    private func slowStart(_ track: inout Track) -> Bool {
        guard let left = track.slowStart, let weight = track.weight else { return false }
        if left > 0 {
            if isTooHeavy(track) { return false }
            track.slowStart = left - 1
            if left > 1 {
                track.reason = "Bodyweight for the first three workouts, however easy. \(left - 1) to go."
                return true
            }
        } else {
            let logged = sets.compactMap(\.repsLeft)
            guard logged.count == sets.count else { return false }
            guard logged.allSatisfy({ $0 >= 4 }) else {
                // A poor result after breaking a fixed order is ignored, so the slow start isn't over.
                if cameTooLate && shortfall(bigStep: false) != nil { return false }
                track.slowStart = nil
                return false
            }
        }
        guard let next = weights.next(above: weight) else { return false }
        track.move(to: next, left > 0
            ? "Hold \(say(next).dropFirst()) now that the three bodyweight workouts are done."
            : "Up to \(say(next)): no pain, and every set had 4 or more left.")
        return true
    }

    /// Stopping early, going lighter partway or leaving reps left blank doesn't hide a weight that was
    /// too heavy. Only sets at the planned weight count.
    /// - Returns: whether it was too heavy.
    private func tooHeavyDespiteStopping(_ track: inout Track) -> Bool {
        guard let weight = track.weight, !cameTooLate, (gap ?? 0) <= Self.comebackAfter else { return false }
        let floor = bottom - (track.allowance > 0 ? 2 : 0)
        let failed = sets.filter { $0.weight == weight && $0.reps < floor }
        guard failed.count >= 2 || failed.first.map({ $0 == allSets[0] }) ?? false else { return false }
        track.allowance = max(0, track.allowance - 1)
        wasTooHeavy(&track, at: weight)
        return true
    }

    private func isTooHeavy(_ track: Track) -> Bool {
        let floor = bottom - (track.allowance > 0 ? 2 : 0)
        return allSets[0].reps < floor || sets.count(where: { $0.reps < floor }) >= 2
    }

    /// Why the workout wasn't good, or `nil` if it was.
    private func shortfall(bigStep: Bool) -> String? {
        if allSets[0].reps < top { return "The first set needs \(top) reps and got \(allSets[0].reps)." }
        let others = bigStep ? top - 1 : bottom + 1
        if let low = sets.dropFirst().first(where: { $0.reps < others }) {
            let why = bigStep ? "The next step up is a big one, so every" : "Every"
            return "\(why) set after the first needs \(others) reps, and one got \(low.reps)."
        }
        for (index, set) in sets.enumerated() {
            let least = index == sets.count - 1 ? max(0, intendedLeft - 1) : intendedLeft
            if let left = set.repsLeft, left < least {
                return "Set \(index + 1) ended with \(left) left instead of \(least)."
            }
        }
        return nil
    }

    private func judge(_ track: inout Track) {
        guard let weight = track.weight else { return }
        let stay = "Stay at \(say(weight))."
        if sets.count < needed || sets.contains(where: { $0.repsLeft == nil }),
           tooHeavyDespiteStopping(&track) {
            return
        }
        if sets.count < needed {
            track.reason = "\(stay) Last time didn't count because it had fewer than \(needed) sets."
            return
        }
        if sets.contains(where: { $0.repsLeft == nil }) {
            track.reason = "\(stay) Last time didn't count because reps left weren't logged for every set."
            return
        }

        let big = !exercise.isBodyweight && weights.stepIsBig(from: weight)
        let problem = shortfall(bigStep: big)
        if problem != nil && cameTooLate {
            track.reason = "\(stay) Last time didn't count because it came after an exercise that should follow it."
            return
        }

        let heavy = isTooHeavy(track)
        noteReps(&track)
        track.allowance = max(0, track.allowance - 1)
        if heavy {
            wasTooHeavy(&track, at: weight)
            return
        }
        track.wentUpFrom = nil
        track.tooHeavy = 0

        let far = exercise != .squat && exercise != .hipExtension && !isGentle
            && sets.allSatisfy { $0.reps >= top && ($0.repsLeft ?? 0) >= 3 }
        track.goodIfStepIsSmall = shortfall(bigStep: false) == nil ? track.goodIfStepIsSmall + 1 : 0
        if far || track.goodIfStepIsSmall >= 2, let guess = weights.next(above: weight),
           !weights.known.contains(guess) {
            track.nextWeightQuestion = .init(above: weight, guess: guess)
        }

        if let problem {
            track.good = 0
            track.reason = "\(stay) \(problem)"
            return
        }
        track.good += 1

        let farTooEasy = far && !big
        guard farTooEasy || track.good >= 2 else {
            track.reason = "\(stay) Last time was good. One more like it and the weight goes up."
            return
        }
        guard let next = weights.next(above: weight) else {
            track.reason = "\(stay) It's the heaviest weight available."
            return
        }
        track.move(to: next, bigStep: big, "Up from \(say(weight)) to \(say(next)): "
            + (farTooEasy ? "last time was far too easy." : "two good workouts in a row."))
    }

    private func wasTooHeavy(_ track: inout Track, at weight: Double) {
        let previous = track.wentUpFrom
        track.wentUpFrom = nil
        track.good = 0
        track.goodIfStepIsSmall = 0
        track.tooHeavy += 1
        if let previous {
            track.move(to: previous, "Back to \(say(previous)): \(say(weight)) was too heavy the first time.")
        } else if track.tooHeavy >= 2 {
            goDown(&track, from: weight)
        } else {
            track.reason = "Stay at \(say(weight)). It was too heavy last time. If that happens again, it goes down."
        }
    }

    /// After two too-heavy workouts in a row. The coach moves on to the replacement when the count
    /// stays at 2, which only happens at bodyweight.
    private func goDown(_ track: inout Track, from weight: Double) {
        let lower: Double? = switch exercise {
        case .chinUp: weights.next(below: weight)
        case .hipExtension: weight > 0 ? 0 : nil
        default: weights.atLeast5PercentLighter(than: weight)
        }
        if let lower {
            // Losing reps is what brought it down, so it still counts as slipping.
            let declines = track.declines
            defer { track.declines = declines }
            track.move(to: lower, "Down from \(say(weight)) to \(say(lower)): too heavy two workouts in a row.")
        } else if !exercise.isBodyweight {
            track.restartCount()
            track.reason = "Stay at \(say(weight)). It was too heavy twice, but there is nothing lighter."
        }
    }

    /// Fewer reps than last time at the same weight, over the sets both workouts have.
    private func noteReps(_ track: inout Track) {
        let reps = sets.map(\.reps)
        if !track.lastReps.isEmpty {
            let shared = min(reps.count, track.lastReps.count)
            let fewer = reps.prefix(shared).reduce(0, +) < track.lastReps.prefix(shared).reduce(0, +)
            track.declines = fewer ? track.declines + 1 : 0
            if fewer { track.lastDecline = day }
        } else {
            track.declines = 0
        }
        track.lastReps = reps
    }
}
