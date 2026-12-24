import Foundation

/// One exercise's weight over time, with the result in words.
public struct ProgressSummary: Equatable, Sendable {
    public struct Point: Equatable, Sendable, Identifiable {
        public let day: CalendarDay
        public let weight: Double
        public let id: UUID
    }

    public let exercise: Exercise
    public let points: [Point]

    /// - Returns: `nil` if it has never been done.
    public init?(_ log: TrainingLog, _ slot: Slot) {
        exercise = Program.rules(for: slot).exercise
        let exercise = exercise
        points = log.workouts.compactMap { workout in
            // The heaviest of the day.
            workout[slot]?.done(exercise).compactMap(\.weight).max().map { Point(day: workout.day, weight: $0, id: workout.id) }
        }
        if points.isEmpty { return nil }
    }

    /// "Up 20 lb in 8 weeks"
    public var words: String {
        guard let first = points.first, let last = points.last, points.count > 1 else {
            return "One workout so far"
        }
        let change = last.weight - first.weight, days = last.day - first.day
        let time = days < 14 ? count(max(1, days), "day") : count(Int((Double(days) / 7).rounded()), "week")
        if change == 0 { return "Same weight after \(time)" }
        return "\(change > 0 ? "Up" : "Down") \(Exercise.number(abs(change))) lb in \(time)"
    }

    /// Bench has one line for each day.
    public static func title(_ slot: Slot) -> String {
        let rules = Program.rules(for: slot)
        return rules.exercise == .bench ? "Bench, workout \(rules.letter.rawValue)" : rules.exercise.title
    }
}
