import Foundation
@_exported import Progression

public enum Device: String, Codable, Sendable { case phone, watch }

/// One set of one line of the program. Numbers start at 1. Bonus sets come after the normal ones.
public struct SetRef: Hashable, Codable, Sendable {
    public var slot: Slot
    public var number: Int

    public init(_ slot: Slot, _ number: Int) {
        self.slot = slot
        self.number = number
    }
}

public enum SkipReason: String, Codable, CaseIterable, Sendable {
    case shortOnTime, tooTired, equipmentBusy, itHurts, other

    public var label: String {
        switch self {
        case .shortOnTime: "Short on time"
        case .tooTired: "Too tired"
        case .equipmentBusy: "Equipment busy"
        case .itHurts: "It hurts"
        case .other: "Other"
        }
    }
}

/// A place in today's list: one exercise, two that alternate, or a bonus set.
public struct Station: Hashable, Codable, Sendable, Identifiable {
    public var slots: [Slot]
    /// Extra sets of an exercise that is also in the list, such as a fourth lateral raise set.
    public var isBonusSet: Bool

    public init(_ slots: [Slot], isBonusSet: Bool = false) {
        self.slots = slots
        self.isBonusSet = isBonusSet
    }

    public var id: String { slots.map(\.rawValue).joined(separator: "+") + (isBonusSet ? "-bonus" : "") }
    /// Optional: never missed, and not in the finish time.
    public var isBonus: Bool { isBonusSet || slots.allSatisfy { Program.rules(for: $0).isBonus } }
    public var isPair: Bool { slots.count > 1 }
}

/// What was really done in a set.
public struct Performance: Equatable, Codable, Sendable {
    public var exercise: Exercise
    public var weight: Double
    public var reps: Int
    /// 4 means 4 or more.
    public var repsLeft: Int?
    /// `nil` when the set was logged without Start. Never guessed.
    public var start: Date?
    public var end: Date

    public init(_ exercise: Exercise, weight: Double, reps: Int, repsLeft: Int?, start: Date?, end: Date) {
        self.exercise = exercise
        self.weight = weight
        self.reps = reps
        self.repsLeft = repsLeft
        self.start = start
        self.end = end
    }
}

public enum PainResponse: String, Codable, Sendable {
    case wentLighter, shorterRange, switched, stopped
    /// Reported on a finished set, when that exercise was already over.
    case afterwards
}

public struct Beginning: Equatable, Codable, Sendable {
    public var plan: WorkoutPlan
    public var day: CalendarDay
    public var time: Date
    public var order: [Station]
    /// The answer to "Does your lower back hurt today?". `nil` if blank or not asked.
    public var backHurts: Bool?

    public init(plan: WorkoutPlan, day: CalendarDay, time: Date, order: [Station]? = nil, backHurts: Bool? = nil) {
        self.plan = plan
        self.day = day
        self.time = time
        self.order = order ?? Station.usualOrder(for: plan)
        self.backHurts = backHurts
    }
}

public enum WeightAnswer: String, Codable, Sendable {
    case backToPlan, keep
    /// The recommended weight doesn't exist on this machine.
    case notAvailable
}

/// Everything that can happen in a workout. Each names exactly what it applies to, so that events made on
/// two devices that were out of touch still mean the same after they are merged.
public enum Action: Equatable, Codable, Sendable {
    case began(Beginning)
    case warmedUp(Slot)
    case started(SetRef, at: Date)
    /// "Already did it": ready to enter a set that has no start time.
    case enteredWithoutStart(SetRef)
    case undidStart
    /// The set being done belongs to another exercise. Keeps the start time.
    case reassigned(SetRef)
    case logged(SetRef, Performance)
    case corrected(SetRef, weight: Double, reps: Int, repsLeft: Int?)
    case noted(SetRef, String)
    case skipped([SetRef], SkipReason)
    case unskipped([SetRef])
    /// For the remaining sets.
    case changedWeight(Slot, Double)
    case replaced(Slot)
    /// - Parameter set: the number of the set that hurt. Without it, the last one done at that weight.
    case hurt(Slot, Exercise, Pain.Place, PainResponse, weight: Double?, set: Int? = nil)
    case ordered([Station])
    case putOrderBack
    /// Do one set of this exercise next, then return to the plan. `nil` goes back at once.
    case picked(Slot?)
    case startedBonus(Station)
    case declinedBonus
    case endedEarly(SkipReason)
    case undidEnd
    /// `real` is `nil` for "Not sure".
    case answeredNextWeight(Exercise, above: Double, guess: Double, real: Double?)
    case answeredPain(Slot, Exercise, Pain.PainFree)
    case answeredWeight(Slot, Exercise, WeightAnswer)
    case answeredFourthSets(skip: Bool)
    /// A new plan for an exercise that hasn't started, after a weight was changed in Settings or History.
    case replanned(SlotPlan)
    /// - Parameter byItself: nobody tapped Finish, so the last set is the end.
    case finished(at: Date, byItself: Bool)
    case deleted
    /// The Watch is recording this workout in Apple Health, so the phone doesn't have to.
    case recordingInHealth
}

public struct Event: Equatable, Codable, Sendable, Identifiable {
    public let id: UUID
    public let workout: UUID
    /// Decides the order. Always later than every event the device had seen.
    public let at: Date
    public let device: Device
    public let action: Action

    public init(id: UUID = UUID(), workout: UUID, at: Date, device: Device, _ action: Action) {
        self.id = id
        self.workout = workout
        self.at = at
        self.device = device
        self.action = action
    }

    static func isBefore(_ a: Event, _ b: Event) -> Bool {
        (a.at, a.device.rawValue, a.id.uuidString) < (b.at, b.device.rawValue, b.id.uuidString)
    }
}

extension Station {
    /// The program's order, without exercises that are skipped today.
    public static func usualOrder(for plan: WorkoutPlan) -> [Station] {
        var result: [Station] = []
        let slots = plan.slots.filter { $0.prescription != nil }.map(\.slot)
        for slot in slots {
            if Program.alternating.contains(slot) {
                if slot == slots.first(where: Program.alternating.contains) {
                    result.append(Station(slots.filter(Program.alternating.contains)))
                }
            } else {
                result.append(Station([slot]))
            }
        }
        for slotPlan in plan.slots where (slotPlan.prescription?.bonusSets ?? 0) > 0 {
            result.append(Station([slotPlan.slot], isBonusSet: true))
        }
        return result
    }
}
