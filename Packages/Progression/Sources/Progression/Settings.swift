/// Personal settings. They come from private storage and are never written in this repo.
public struct Settings: Equatable, Codable, Sendable {
    /// Fewer sets and more reps left for the first few workouts of an exercise.
    public struct GentleStart: Equatable, Codable, Sendable {
        public var workouts: Int
        public var sets: Int
        public var repsLeft: Int

        public init(workouts: Int, sets: Int, repsLeft: Int) {
            self.workouts = workouts
            self.sets = sets
            self.repsLeft = repsLeft
        }
    }

    /// What to do when an exercise keeps hurting. Without one, the general pain rules apply each time.
    public enum RepeatedPain: Equatable, Codable, Sendable {
        /// The second time it hurts, stop doing it.
        case drop
        /// The first time, restart at this weight. Twice in a row, use the replacement until settled first.
        case restart(at: Double)
    }

    /// An exercise in a slot. Each has its own weight.
    public struct Key: Hashable, Codable, Sendable {
        public let slot: Slot
        public let exercise: Exercise

        public init(_ slot: Slot, _ exercise: Exercise) {
            self.slot = slot
            self.exercise = exercise
        }
    }

    /// Exercises with no starting weight begin with "find a weight".
    public var startingWeights: [Key: Double]
    /// Real weights, where already known. Otherwise the coach starts from `Exercise.usualWeights` and learns
    /// from the log.
    public var weights: [Exercise: Weights]
    public var gentleStarts: [Slot: GentleStart]
    public var repeatedPain: [Slot: RepeatedPain]

    public init(
        startingWeights: [Key: Double] = [:], weights: [Exercise: Weights] = [:],
        gentleStarts: [Slot: GentleStart] = [:], repeatedPain: [Slot: RepeatedPain] = [:]
    ) {
        self.startingWeights = startingWeights
        self.weights = weights
        self.gentleStarts = gentleStarts
        self.repeatedPain = repeatedPain
    }
}
