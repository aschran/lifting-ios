/// Where one exercise in one slot stands.
struct Track: Equatable, Codable, Sendable {
    /// The weight for next time. `nil` until found.
    var weight: Double?
    var reason: String
    /// Where to go on while a weight still has to be found.
    var tried: Double?
    /// The weight that hurt last time, while a weight still has to be found. Finding stays below it next time.
    var hurtWhileFinding: Double?

    /// Good workouts in a row, and too-heavy workouts in a row, at this weight.
    var good = 0
    var tooHeavy = 0
    /// Good workouts in a row by the ordinary test, even when the next step is big.
    var goodIfStepIsSmall = 0
    var nextWeightQuestion: Prescription.NextWeightQuestion?
    /// The previous weight, until the first counted workout after going up.
    var wentUpFrom: Double?
    /// Workouts left in which reps may be up to 2 below the range, after a big step.
    var allowance = 0

    /// Coming back after pain: the old weight, and the weight at which normal rules take over.
    var old: Double?
    var normalAt: Double?
    /// Squats after back pain. Everything else climbs about 10% at a time until within 10% of the old weight.
    var climbsOneStepAtATime = false

    /// Hip extensions start slowly: bodyweight workouts still to do. 0 means adding weight after each
    /// workout. `nil` means normal rules.
    var slowStart: Int?
    /// The slow start is a repeat because of back pain, not the first one or one after time off.
    var slowStartIsAfterPain = false

    /// Workouts done, for a gentle start.
    var workouts = 0
    var pains = 0
    var hurtLastTime = false
    /// Counts as recent practice, because the weight was chosen by hand on that day.
    var setByHand: CalendarDay?

    /// For spotting several exercises slipping at once.
    var lastReps: [Int] = []
    var declines = 0
    var lastDecline: CalendarDay?
    /// A pain rule fixed the next weight, so time off doesn't change it.
    var ignoresTimeOff = false

    /// A raise that hasn't been tried yet doesn't count.
    private var lastLifted: Double? { weight == nil ? nil : wentUpFrom ?? weight }

    var isComingBack: Bool { old != nil }
    var isComingBackFromPain: Bool { isComingBack || slowStart != nil && slowStartIsAfterPain }

    mutating func restartCount() {
        good = 0
        goodIfStepIsSmall = 0
        tooHeavy = 0
    }

    /// Changes the weight, which restarts every count that belongs to it.
    mutating func move(to new: Double?, bigStep: Bool = false, _ why: String) {
        if new != weight {
            wentUpFrom = if let base = lastLifted, let new, new > base { base } else { nil }
            allowance = bigStep ? 4 : 0
            lastReps = []
            declines = 0
        }
        restartCount()
        tried = nil
        hurtWhileFinding = nil
        weight = new
        reason = why
    }

    /// A weight picked by hand. A heavier one counts as going up, with the usual allowance after a big step.
    mutating func choose(_ new: Double, for exercise: Exercise, _ why: String) {
        guard new != weight else { return }
        let isBig = !exercise.isBodyweight && lastLifted.map { new > $0 * 1.05 + 0.001 } ?? false
        move(to: new, bigStep: isBig, why)
    }

    mutating func startComingBack(at new: Double, old: Double, normalAt: Double, _ why: String) {
        move(to: new, why)
        wentUpFrom = nil
        self.old = new < normalAt - 0.001 ? old : nil
        self.normalAt = self.old == nil ? nil : normalAt
        if self.old == nil { climbsOneStepAtATime = false }
    }

    mutating func finishComingBackIfReady() {
        if let weight, let normalAt, weight >= normalAt - 0.001 {
            old = nil
            self.normalAt = nil
            climbsOneStepAtATime = false
        }
    }
}
