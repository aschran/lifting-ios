/// The four workouts, done in order.
public enum Letter: String, CaseIterable, Sendable {
    case a = "A", b = "B", c = "C", d = "D"

    public var next: Letter {
        switch self {
        case .a: .b
        case .b: .c
        case .c: .d
        case .d: .a
        }
    }
}

public enum Exercise: String, CaseIterable, Sendable {
    case squat = "Back squat"
    case legCurl = "Seated leg curl"
    case facePull = "Cable face pull"
    case bench = "Barbell bench press"
    case row = "Chest-supported row"
    case triceps = "Overhead cable triceps extension"
    case curl = "Cable curl"
    case legExtension = "Leg extension"
    case hipExtension = "45° hip extension"
    case crunch = "Crunch machine"
    case calfRaise = "Standing calf raise"
    case chinUp = "Chin-ups"
    case lateralRaise = "Lateral raise machine"
    // Replacements
    case beltSquat = "Belt squat"
    case lyingLegCurl = "Lying leg curl"
    case rearDelt = "Rear delt machine"
    case chestPress = "Chest press machine"
    case otherRow = "Another row with a chest pad"
    case pushdown = "Rope pushdown"
    case hipThrust = "Hip thrust"
    case pulldown = "Lat pulldown, palms facing"
    case dumbbellRaise = "Light dumbbell lateral raises"

    public var name: String { rawValue }

    /// Weight is added to the body, so 0 means bodyweight.
    public var isBodyweight: Bool { self == .chinUp || self == .hipExtension }

    /// Barbell, chin-up and hip extension steps are fixed by the program. Machines vary, so theirs are a guess
    /// until the real ones are known.
    public var usualWeights: Weights {
        switch self {
        case .squat, .bench: Weights(every: 5, from: 45)
        case .chinUp: Weights(every: 2.5, from: 0)
        case .hipExtension: Weights(every: 10, from: 0)
        default: Weights(every: 5, from: 5).guessed
        }
    }

    /// "150 lb", or for bodyweight exercises "bodyweight" or "+10 lb".
    public func describe(_ weight: Double) -> String {
        if isBodyweight && weight == 0 { return "bodyweight" }
        let number = weight == weight.rounded() ? "\(Int(weight))" : "\(weight)"
        return (isBodyweight ? "+" : "") + number + " lb"
    }
}

/// One line of the program. Bench is in two slots, because each bench day has its own weight.
public enum Slot: String, CaseIterable, Sendable {
    case squat, legCurl, facePull
    case benchB, row, triceps, curl
    case legExtension, hipExtension, crunch, calfRaise
    case benchD, chinUp, lateralRaise
}

public struct SlotRules: Equatable, Sendable {
    public let slot: Slot
    public let letter: Letter
    public let exercise: Exercise
    /// `nil` means skip it.
    public let replacement: Exercise?
    public let sets: Int
    public let reps: ClosedRange<Int>
    /// Good reps still possible when a set ends.
    public let repsLeft: Int
    /// Seconds.
    public let rest: Int
    /// The replacement's rep range, when it differs.
    public let replacementReps: ClosedRange<Int>?
    /// Optional sets after the normal ones.
    public let bonusSets: Int
    /// The whole exercise is optional.
    public let isBonus: Bool

    init(
        _ slot: Slot, _ letter: Letter, _ exercise: Exercise, or replacement: Exercise?,
        _ sets: Int, _ reps: ClosedRange<Int>, left: Int, rest: Int,
        replacementReps: ClosedRange<Int>? = nil, bonusSets: Int = 0, isBonus: Bool = false
    ) {
        self.slot = slot
        self.letter = letter
        self.exercise = exercise
        self.replacement = replacement
        self.sets = sets
        self.reps = reps
        repsLeft = left
        self.rest = rest
        self.replacementReps = replacementReps
        self.bonusSets = bonusSets
        self.isBonus = isBonus
    }

    public func reps(for exercise: Exercise) -> ClosedRange<Int> {
        exercise == self.exercise ? reps : replacementReps ?? reps
    }
}

/// The training program as data. It mirrors PROGRAM.md: change both together.
public enum Program {
    public static let slots: [SlotRules] = [
        SlotRules(.squat, .a, .squat, or: .beltSquat, 4, 5...8, left: 2, rest: 150, replacementReps: 8...12),
        SlotRules(.legCurl, .a, .legCurl, or: .lyingLegCurl, 3, 8...12, left: 1, rest: 90),
        SlotRules(.facePull, .a, .facePull, or: .rearDelt, 3, 10...15, left: 1, rest: 90),

        SlotRules(.benchB, .b, .bench, or: .chestPress, 4, 5...8, left: 2, rest: 150),
        SlotRules(.row, .b, .row, or: .otherRow, 3, 8...12, left: 1, rest: 120),
        SlotRules(.triceps, .b, .triceps, or: .pushdown, 3, 8...15, left: 1, rest: 60),
        SlotRules(.curl, .b, .curl, or: nil, 3, 8...12, left: 1, rest: 60),

        SlotRules(.legExtension, .c, .legExtension, or: .beltSquat, 3, 10...15, left: 1, rest: 90,
                  replacementReps: 8...12),
        SlotRules(.hipExtension, .c, .hipExtension, or: .hipThrust, 3, 8...12, left: 2, rest: 120),
        SlotRules(.crunch, .c, .crunch, or: nil, 3, 10...15, left: 1, rest: 90),
        SlotRules(.calfRaise, .c, .calfRaise, or: nil, 3, 8...12, left: 1, rest: 90, isBonus: true),

        SlotRules(.benchD, .d, .bench, or: .chestPress, 3, 6...10, left: 2, rest: 150),
        SlotRules(.chinUp, .d, .chinUp, or: .pulldown, 3, 6...10, left: 2, rest: 120),
        SlotRules(.lateralRaise, .d, .lateralRaise, or: .dumbbellRaise, 3, 8...12, left: 1, rest: 90, bonusSets: 1),
    ]

    public static func rules(for slot: Slot) -> SlotRules { slots.first { $0.slot == slot }! }
    public static func slots(on letter: Letter) -> [SlotRules] { slots.filter { $0.letter == letter } }

    /// Done in turn, set by set. When curls are skipped, triceps rests for `tricepsRestAlone`.
    public static let alternating: [Slot] = [.triceps, .curl]
    public static let tricepsRestAlone = 90

    /// Exercises that should not swap order. Everything else can.
    public struct FixedOrder: Equatable, Sendable {
        public let first: Slot
        public let then: Slot
        public let why: String
    }

    public static let fixedOrders = [
        FixedOrder(first: .squat, then: .legCurl, why: "Squats should get fresh legs."),
        FixedOrder(first: .benchB, then: .triceps, why: "Tired arms would limit the bench press."),
        FixedOrder(first: .row, then: .curl, why: "Tired arms would limit the row."),
        FixedOrder(first: .hipExtension, then: .crunch, why: "The trunk should be fresh when the back is loaded."),
    ]

    /// The fixed order that starting `slot` now would break. A reason to warn, never to block.
    /// - Parameter unfinished: exercises planned for today that still have normal sets to do.
    public static func orderBroken(byStarting slot: Slot, unfinished: Set<Slot>) -> FixedOrder? {
        fixedOrders.first { $0.then == slot && unfinished.contains($0.first) }
    }

    public enum Cut: Equatable, Sendable {
        case lastSet(Slot)
        case exercise(Slot)
    }

    /// What to leave out when short on time, in order.
    public static func cuts(on letter: Letter) -> [Cut] {
        switch letter {
        case .a: [.lastSet(.squat), .lastSet(.facePull)]
        case .b: [.exercise(.curl), .lastSet(.benchB)]
        case .c: [.exercise(.calfRaise), .lastSet(.crunch)]
        case .d: [.lastSet(.lateralRaise), .lastSet(.benchD)]
        }
    }

    public struct WarmUp: Equatable, Sendable {
        /// 0 is bodyweight.
        public let weight: Double
        public let reps: Int
        /// Do it only if this is the first exercise of the day.
        public var onlyIfFirst = false
    }

    static func warmUps(for exercise: Exercise, at weight: Double, using weights: Weights) -> [WarmUp] {
        switch exercise {
        case .squat, .bench:
            let bar = WarmUp(weight: emptyBar, reps: 5)
            // At light weights some warm-ups would be the bar again, so they are left out.
            return [bar] + [(0.6, 5), (0.8, 3)].compactMap { share, reps in
                guard let easy = easyToLoad(near: share, of: weight), easy > emptyBar else { return nil }
                return WarmUp(weight: easy, reps: reps)
            }
        case .row, .otherRow:
            let light = weights.about(0.6, of: weight)
            return light < weight ? [WarmUp(weight: light, reps: 5, onlyIfFirst: true)] : []
        case .chinUp: return [WarmUp(weight: 0, reps: 5)]
        case .hipExtension: return weight > 0 ? [WarmUp(weight: 0, reps: 5)] : []
        default: return []
        }
    }

    private static let emptyBar = 45.0
    private static let plates = [45, 25, 10, 5, 2.5]

    /// The barbell weight with the fewest plates, at most 5% of the working weight away from its share.
    /// Ties go to the nearest, then the lighter. `nil` if nothing fits.
    private static func easyToLoad(near share: Double, of weight: Double) -> Double? {
        func plateCount(_ total: Double) -> Int {
            var side = (total - emptyBar) / 2
            var count = 0
            for plate in plates {
                let fits = (side / plate).rounded(.down)
                count += Int(fits)
                side -= fits * plate
            }
            return count
        }
        let goal = share * weight
        return stride(from: emptyBar, to: max(weight, emptyBar), by: 5)
            .filter { abs($0 - goal) <= weight * 0.05 + 0.001 }
            .min { (plateCount($0), abs($0 - goal), $0) < (plateCount($1), abs($1 - goal), $1) }
    }
}
