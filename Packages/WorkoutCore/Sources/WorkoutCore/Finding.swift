/// Suggests what to try next while finding a weight. The rules in Progression decide what was found.
public enum Finding {
    public struct Suggestion: Equatable, Sendable {
        public let weight: Double
        public let why: String
    }

    /// Deliberately light, for anyone. Always a guess to correct.
    static func lightStart(_ exercise: Exercise) -> Double {
        switch exercise {
        case .squat, .bench: 45
        case .legCurl, .row, .otherRow, .legExtension, .crunch, .calfRaise, .beltSquat, .hipThrust, .chestPress: 50
        case .lyingLegCurl, .pulldown: 40
        case .facePull, .triceps, .curl, .pushdown, .lateralRaise, .rearDelt: 20
        case .dumbbellRaise: 5
        case .chinUp, .hipExtension: 0
        }
    }

    /// How far one tap on + or − moves the weight.
    public static func step(_ exercise: Exercise) -> Double {
        switch exercise {
        case .chinUp: 2.5
        case .hipExtension: 10
        default: 5
        }
    }

    public static func lightest(_ exercise: Exercise) -> Double {
        switch exercise {
        case .squat, .bench: 45
        case .chinUp, .hipExtension: 0
        default: step(exercise)
        }
    }

    /// Where "Go lighter" starts: about 5% less, or bodyweight for chin-ups.
    public static func lighter(_ exercise: Exercise, than weight: Double) -> Double {
        switch exercise {
        case .chinUp, .hipExtension: 0
        default: max(lightest(exercise), min((weight * 0.95 / 5).rounded(.down) * 5, weight - step(exercise)))
        }
    }

    static func suggestion(
        for exercise: Exercise, old: Double?, after sets: [Performance], target: Prescription, hurtAt: Double? = nil
    ) -> Suggestion {
        let step = step(exercise)
        func rounded(_ weight: Double) -> Double { max(lightest(exercise), (weight / step).rounded(.down) * step) }

        guard let last = sets.last else {
            let start = target.lastTried ?? old.map { rounded($0 * 0.7) } ?? lightStart(exercise)
            return Suggestion(weight: start, why: "Start light. This is a guess, so change it if it looks wrong.")
        }
        let left = last.repsLeft ?? target.repsLeft
        if last.reps < target.reps.lowerBound || left < target.repsLeft {
            let lighter = min(rounded(last.weight * 0.9), last.weight - step)
            let weight = max(lightest(exercise), lighter)
            return weight < last.weight
                ? Suggestion(weight: weight, why: "That was heavy. Try \(exercise.describe(weight)).")
                : Suggestion(weight: weight, why: "Stay at \(exercise.describe(weight)). There is nothing lighter.")
        }
        if last.reps >= target.reps.upperBound && left > target.repsLeft {
            // Four left can mean exactly four, so bigger steps would overshoot. Less for low reps, and while
            // easing in, which is when more than the program's usual reps are left.
            let isEasingIn = target.repsLeft >= 3
            let share = left >= 4 && target.reps.upperBound > 8 && !isEasingIn ? 1.15 : 1.1
            let weight = max(rounded(last.weight * share), last.weight + step)
            // Never back up to a weight that hurt today, however easy the lighter one was.
            if let hurtAt, weight >= hurtAt {
                let most = max(last.weight, (hurtAt / step).rounded(.up) * step - step)
                return Suggestion(weight: most, why: most > last.weight
                    ? "That was easy. Try \(exercise.describe(most)). \(exercise.describe(hurtAt)) hurt."
                    : "Stay at \(exercise.describe(most)), because \(exercise.describe(hurtAt)) hurt.")
            }
            return Suggestion(weight: weight, why: "That was easy. Try \(exercise.describe(weight)).")
        }
        return Suggestion(weight: last.weight, why: "That fits. Stay at \(exercise.describe(last.weight)).")
    }
}

extension WorkoutState.Line {
    /// Shown above Start while finding a weight.
    public var findingAdvice: String? {
        guard isFinding else { return nil }
        let done = doneSets.map(\.set).filter { $0.exercise == exercise }
        let old: Double? = if case .find(let old) = now.target { old } else { nil }
        return Finding.suggestion(for: exercise, old: old, after: done, target: now, hurtAt: hurtAt).why
    }
}
