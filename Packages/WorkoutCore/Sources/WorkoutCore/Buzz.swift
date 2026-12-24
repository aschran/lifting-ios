import Foundation

public struct Buzz: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// 10 seconds left.
        case almost
        /// Rest is over.
        case restOver
        /// 30 seconds over, and nothing was started.
        case restReminder
        /// Started 90 seconds ago and not logged.
        case logReminder
    }

    public let at: Date
    public let kind: Kind
}

extension WorkoutState {
    /// The buzzes still to come if nothing changes. Any change replaces them.
    public func buzzes(after now: Date) -> [Buzz] {
        guard finished == nil, !isDeleted else { return [] }
        let all: [Buzz] = switch phase {
        case .rest(let rest) where !rest.isQuiet:
            [Buzz(at: rest.end - 10, kind: .almost), Buzz(at: rest.end, kind: .restOver),
             Buzz(at: rest.end + 30, kind: .restReminder)]
        case .running(let running): running.start.map { [Buzz(at: $0 + 90, kind: .logReminder)] } ?? []
        default: []
        }
        return all.filter { $0.at > now }
    }
}
