import Foundation

/// How long things take, from past workouts where there are enough of them.
public struct Pace: Equatable, Sendable {
    /// Used until a few workouts are logged.
    static let usualSet: TimeInterval = 40
    static let usualChange: TimeInterval = 144
    static let warmUpSet: TimeInterval = 60
    static let enough = 3

    private var sets: [Exercise: TimeInterval] = [:]
    /// As really taken, which is often longer than planned.
    private var rests: [Exercise: TimeInterval] = [:]
    private var change: TimeInterval = usualChange

    public init(_ workouts: [WorkoutFile] = []) {
        var lengths: [Exercise: [TimeInterval]] = [:]
        var pauses: [Exercise: [TimeInterval]] = [:]
        var changes: [TimeInterval] = []
        for workout in workouts.suffix(24) {
            var previous: (slot: Slot, end: Date)?
            let done = workout.exercises.flatMap { record in record.sets.filter(\.isDone).map { (record.slot, $0) } }
                .sorted { ($0.1.order ?? 0) < ($1.1.order ?? 0) }
            for (slot, set) in done {
                guard let end = set.end?.date else { continue }
                if let start = set.start?.date {
                    lengths[set.exercise, default: []].append(end.timeIntervalSince(start))
                    if let previous {
                        let pause = start.timeIntervalSince(previous.end)
                        let isTurn = Program.alternating.contains(slot) && Program.alternating.contains(previous.slot)
                        if previous.slot == slot || isTurn {
                            pauses[set.exercise, default: []].append(pause)
                        } else if set.number == 1 {
                            changes.append(pause)
                        }
                    }
                }
                previous = (slot, end)
            }
        }
        for (exercise, all) in lengths where all.count >= Self.enough { sets[exercise] = Self.median(all) }
        for (exercise, all) in pauses where all.count >= Self.enough { rests[exercise] = Self.median(all) }
        if changes.count >= Self.enough { change = Self.median(changes) }
    }

    static func median(_ values: [TimeInterval]) -> TimeInterval {
        let sorted = values.sorted(), middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    func set(_ exercise: Exercise) -> TimeInterval { sets[exercise] ?? Self.usualSet }

    /// Time still needed for the main sets.
    public func remaining(_ state: WorkoutState, now: Date) -> TimeInterval {
        var total: TimeInterval = 0
        if case .rest(let rest) = state.phase { total += max(0, rest.end.timeIntervalSince(now)) }
        for station in state.order where !station.isBonus && !state.isDone(station) {
            var isNew = true
            for slot in station.slots {
                guard let line = state[slot] else { continue }
                let left = line.unresolved.count
                total += Double(left) * (set(line.exercise) + rest(line, in: station, state))
                if left > 0 && !line.warmedUp { total += Double(warmUps(line, in: station, state)) * Self.warmUpSet }
                if line.isStarted { isNew = false }
            }
            if isNew && state.current?.station != station { total += change }
        }
        if case .running(let running) = state.phase, let start = running.start, let line = state[running.ref.slot] {
            total -= min(set(line.exercise), now.timeIntervalSince(start))
        }
        return max(0, total)
    }

    /// Some warm-ups are only for the first exercise of the day.
    private func warmUps(_ line: WorkoutState.Line, in station: Station, _ state: WorkoutState) -> Int {
        let isFirst = state.doneCount == 0 && (state.current?.station ?? state.order.first) == station
        return line.warmUps.count { isFirst || !$0.onlyIfFirst }
    }

    private func rest(_ line: WorkoutState.Line, in station: Station, _ state: WorkoutState) -> TimeInterval {
        rests[line.exercise] ?? TimeInterval(station.isPair && state[.curl]?.isDone == false ? 60
            : line.slot == .triceps ? Program.tricepsRestAlone : line.now.rest)
    }

    /// Rounded to 5 minutes.
    public func finish(_ state: WorkoutState, now: Date) -> Date {
        let seconds = (now.timeIntervalSince1970 + remaining(state, now: now)) / 300
        return Date(timeIntervalSince1970: seconds.rounded() * 300)
    }

    /// Minutes saved by leaving sets out.
    public func minutesSaved(_ state: WorkoutState, skipping refs: [SetRef], now: Date) -> Int {
        let after = state.skipping(refs)
        return max(1, Int(((remaining(state, now: now) - remaining(after, now: now)) / 60).rounded()))
    }
}

extension WorkoutState {
    /// The program's cuts that would still save time, in its order.
    public var cuts: [(cut: Program.Cut, sets: [SetRef])] {
        Program.cuts(on: beginning.plan.letter).compactMap { cut in
            let (slot, numbers): (Slot, [Int]) = switch cut {
            case .lastSet(let slot): (slot, self[slot]?.unresolved.suffix(1).filter { $0 == self[slot]?.normalSets } ?? [])
            case .exercise(let slot): (slot, self[slot]?.unresolved ?? [])
            }
            // Bonus sets aren't in the finish time, so cutting them saves nothing. Only the last of 3 or 4.
            guard !numbers.isEmpty, !Program.rules(for: slot).isBonus, cut != .lastSet(.lateralRaise) else { return nil }
            if case .lastSet = cut, self[slot]!.normalSets < Program.rules(for: slot).sets { return nil }
            let refs = numbers.map { SetRef(slot, $0) }
            if let running, refs.contains(running.ref) { return nil }
            return (cut, refs)
        }
    }

    func skipping(_ refs: [SetRef]) -> WorkoutState {
        var copy = self
        for ref in refs where copy[ref.slot]?.isResolved(ref.number) == false {
            copy[ref.slot]!.sets[ref.number] = SetState(outcome: .skipped(.shortOnTime))
        }
        return copy
    }
}
