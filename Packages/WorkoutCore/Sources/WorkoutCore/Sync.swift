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
        /// Messages can overtake each other, so an older one must not undo a newer one.
        public var madeAt: Date

        public init(context: RulesContext, nextWorkout: String, saved: [UUID: Int], madeAt: Date) {
            self.madeAt = madeAt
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

    /// Whether sending this again would tell the other device nothing new.
    public func saysTheSame(as other: SyncMessage?) -> Bool {
        guard let other, Set(events.map(\.id)) == Set(other.events.map(\.id)) else { return false }
        return phone?.context == other.phone?.context && phone?.nextWorkout == other.phone?.nextWorkout
            && phone?.saved == other.phone?.saved
    }
}

extension [Event] {
    /// The workouts these belong to, and their events.
    var byWorkout: [UUID: [Event]] { Dictionary(grouping: self, by: \.workout) }
}
