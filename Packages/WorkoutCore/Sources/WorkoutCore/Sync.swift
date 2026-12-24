import Foundation

/// What one device tells the other. Always the whole of every workout that isn't settled, so any one
/// message is enough to catch up, and a message that arrives twice or late does no harm.
public struct SyncMessage: Codable, Equatable, Sendable {
    /// From the phone only.
    public struct FromPhone: Codable, Equatable, Sendable {
        /// The rules' view before the workout in progress.
        public var context: RulesContext
        public var nextWorkout: String
        /// How many of the Watch's own events the phone has saved, by workout, so the Watch can let go.
        public var saved: [UUID: Int]

        public init(context: RulesContext, nextWorkout: String, saved: [UUID: Int]) {
            self.context = context
            self.nextWorkout = nextWorkout
            self.saved = saved
        }
    }

    public var phone: FromPhone?
    public var events: [Event]

    public init(phone: FromPhone? = nil, events: [Event]) {
        self.phone = phone
        self.events = events
    }
}

extension [Event] {
    /// The workouts these belong to, and their events.
    var byWorkout: [UUID: [Event]] { Dictionary(grouping: self, by: \.workout) }
}
