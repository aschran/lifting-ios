/// The weights an exercise can really be loaded with, in pounds, lightest first.
public struct Weights: Equatable, Sendable {
    public private(set) var all: [Double]
    /// Those that are certain. The rest are guesses from a usual step.
    private(set) var known: Set<Double>

    init(all: [Double], known: Set<Double>) {
        self.all = all
        self.known = known
    }

    public init(_ weights: [Double]) {
        all = Set(weights).sorted()
        known = Set(weights)
    }

    public init(every step: Double, from lightest: Double, through heaviest: Double = 1000) {
        self.init(Array(stride(from: lightest, through: heaviest, by: step)))
    }

    /// Weights that are certain, with nothing in between them. Lighter and heavier ones stay a guess.
    public init(known: [Double], for exercise: Exercise) {
        self = exercise.usualWeights
        guard let lightest = known.min(), let heaviest = known.max() else { return }
        all.removeAll { (lightest...heaviest).contains($0) }
        self.known = self.known.filter { !(lightest...heaviest).contains($0) }
        for weight in known { add(weight) }
    }

    /// The same weights, but only as a guess.
    var guessed: Weights {
        var copy = self
        copy.known = []
        return copy
    }

    mutating func add(_ weight: Double) {
        if known.contains(weight) { return }
        all = Set(all + [weight]).sorted()
        known.insert(weight)
    }

    /// The machine has `real` where `guess` was expected, so nothing from the guess up to it exists.
    mutating func correct(_ guess: Double, to real: Double) {
        let wrong = min(guess, real)...max(guess, real)
        all.removeAll { wrong.contains($0) }
        known = known.filter { !wrong.contains($0) }
        add(real)
    }

    func next(above weight: Double) -> Double? { all.first { $0 > weight + 0.001 } }
    func next(below weight: Double) -> Double? { all.last { $0 < weight - 0.001 } }

    /// The closest real weight to `share` of `weight`, but always lighter unless nothing is.
    func about(_ share: Double, of weight: Double) -> Double {
        let goal = weight * share
        return all.filter { $0 < weight - 0.001 }
            .min { (abs($0 - goal), $0) < (abs($1 - goal), $1) } ?? weight
    }

    /// Halfway between two weights, the lighter one.
    func closest(to goal: Double) -> Double {
        let goal = goal - 0.001
        return all.min { (abs($0 - goal), $0) < (abs($1 - goal), $1) } ?? goal
    }

    /// The heaviest real weight at least 5% lighter, or the lightest there is.
    func atLeast5PercentLighter(than weight: Double) -> Double? {
        all.last { $0 <= weight * 0.95 + 0.001 } ?? next(below: weight)
    }

    /// Whether going up one step from `weight` adds more than 5%.
    func stepIsBig(from weight: Double) -> Bool {
        guard let up = next(above: weight), weight > 0 else { return false }
        return up > weight * 1.05 + 0.001
    }
}
