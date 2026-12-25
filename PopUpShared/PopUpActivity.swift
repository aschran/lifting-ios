import ActivityKit
import AppIntents
import WorkoutCore

/// The timer in the Dynamic Island and on the lock screen.
struct PopUpAttributes: ActivityAttributes {
    typealias ContentState = PopUp
    /// "B: upper"
    var workout: String
    /// Tapping the timer opens the workout.
    static let link = URL(string: "lifting://workout")
}

/// What the pop-up's buttons do. The buttons are compiled into both the app and its widget, but always run
/// in the app, which fills this in when it opens.
@MainActor
enum PopUpActions {
    static var perform: @MainActor (PopUpAction) async -> Void = { _ in }
    static func run(_ action: PopUpAction) async { await perform(action) }
}

enum PopUpAction: Sendable {
    case start, alreadyDid, fix
    case changeReps(Int)
    /// Logs the set, or saves the fix.
    case repsLeft(Int)
}

struct StartSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Start set"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await PopUpActions.run(.start)
        return .result()
    }
}

struct AlreadyDidIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Already did it"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await PopUpActions.run(.alreadyDid)
        return .result()
    }
}

struct FixLastSetIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Fix last set"
    static let isDiscoverable = false
    func perform() async throws -> some IntentResult {
        await PopUpActions.run(.fix)
        return .result()
    }
}

struct ChangeRepsIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change reps"
    static let isDiscoverable = false
    @Parameter(title: "Step") var step: Int

    init() {}
    init(_ step: Int) { self.step = step }

    func perform() async throws -> some IntentResult {
        await PopUpActions.run(.changeReps(step))
        return .result()
    }
}

struct RepsLeftIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Save set"
    static let isDiscoverable = false
    @Parameter(title: "Reps in reserve") var left: Int

    init() {}
    init(_ left: Int) { self.left = left }

    func perform() async throws -> some IntentResult {
        await PopUpActions.run(.repsLeft(left))
        return .result()
    }
}
