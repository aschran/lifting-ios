/// Warnings about a poor order. They never block anything.
public struct OrderWarning: Equatable, Sendable {
    public let first: Slot
    public let then: Slot
    /// "Tired hamstrings would weaken your squat."
    public let why: String
    /// "After leg curls", for the exercise that comes too late.
    public let mark: String

    static let all: [OrderWarning] = Program.fixedOrders.map { order in
        let (why, mark) = switch (order.first, order.then) {
        case (.squat, .legCurl): ("Tired hamstrings would weaken your squat.", "After leg curls")
        case (.benchB, .triceps): ("Tired triceps would weaken your bench.", "After triceps")
        case (.row, .curl): ("Tired biceps would weaken your row.", "After curls")
        case (.hipExtension, .crunch): ("Tired abs support your back less.", "After crunches")
        default: (order.why, "Late")
        }
        return OrderWarning(first: order.first, then: order.then, why: why, mark: mark)
    }

    /// Fixed orders broken by this list, among exercises that aren't done yet.
    public static func broken(in order: [Station], isDone: (Slot) -> Bool = { _ in false }) -> [OrderWarning] {
        all.filter { rule in
            guard !isDone(rule.first), !isDone(rule.then),
                  let first = order.firstIndex(where: { $0.slots.contains(rule.first) }),
                  let then = order.firstIndex(where: { $0.slots.contains(rule.then) }) else { return false }
            return then < first
        }
    }
}

extension WorkoutState {
    var hasPoorOrder: Bool { !orderWarnings(in: order).isEmpty }

    public func orderWarnings(in order: [Station]) -> [OrderWarning] {
        OrderWarning.broken(in: order) { self[$0]?.isDone ?? true }
    }

    /// The mark on an exercise that comes too late.
    public func lateMark(for station: Station) -> OrderWarning? {
        orderWarnings(in: order).first { station.slots.contains($0.first) && !station.isBonusSet }
    }

    public var canPutOrderBack: Bool { previousOrder != nil && hasPoorOrder && running == nil }

    /// Why starting this exercise now isn't ideal. Shown until its first set is logged.
    public func warning(ifStarting station: Station) -> OrderWarning? {
        OrderWarning.all.first { rule in
            station.slots.contains(rule.then) && self[rule.then]?.isStarted == false
                && self[rule.first]?.isDone == false
        }
    }

    /// The list with one exercise moved to be next. Finished ones stay on top.
    public func order(doingFirst station: Station) -> [Station] {
        let rest = order.filter { $0 != station }
        return rest.filter(isDone) + [station] + rest.filter { !isDone($0) }
    }

    /// The list after dragging one unfinished exercise to a place among the unfinished ones.
    public func order(moving station: Station, to place: Int) -> [Station] {
        var open = order.filter { !isDone($0) && $0 != station }
        open.insert(station, at: min(max(0, place), open.count))
        return order.filter(isDone) + open
    }
}
