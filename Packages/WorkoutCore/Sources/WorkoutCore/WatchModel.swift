import Foundation
import Observation

/// Everything the Watch app does, without any screens. It can run and finish a workout with the phone out
/// of reach, and tells it everything later.
@MainActor @Observable
public final class WatchModel {
    public private(set) var session: Session? {
        didSet { verdict = Verdict(session, now: now()) }
    }
    public private(set) var verdict = Verdict(nil, now: .distantPast)
    /// "B: upper", for the screen shown between workouts.
    public private(set) var nextWorkout: String?
    /// True after finishing, until another workout starts or the day ends.
    public var justFinished: Bool { finishedOn == Stamp(now()).day }
    private var finishedOn: CalendarDay?
    /// When the last workout ended. A forgotten one ended with its last set.
    @ObservationIgnored public private(set) var lastFinish: Date?
    public var saveError = false

    /// The reps shown while logging, changed with the crown.
    public var draftReps = 0
    @ObservationIgnored private var taps = TapGuard()

    @ObservationIgnored public var changed: () -> Void = {}
    @ObservationIgnored private let store: FileStore
    @ObservationIgnored public let now: () -> Date
    /// Workouts the phone may not know everything about yet.
    @ObservationIgnored private var journals: [UUID: [Event]] = [:]
    @ObservationIgnored private var context: RulesContext
    @ObservationIgnored private var heardAt = Date.distantPast

    public init(store: FileStore, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.now = now
        let saved = store.load(SyncMessage.FromPhone.self, from: "phone")
        context = saved?.context ?? RulesContext()
        nextWorkout = saved?.nextWorkout
        heardAt = saved?.madeAt ?? .distantPast
        for id in store.journals() { journals[id] = store.events(of: id) }
        choose()
        if let state = session?.state, let running = state.running { draftReps = state[running.ref.slot]?.usualReps ?? 0 }
        verdict = Verdict(session, now: now())
    }

    /// Shows the newest workout if it is still going. An older one that never ended here is over: the phone
    /// has started another since, and says how it ended.
    private func choose() {
        let was = session?.state.id
        session = journals.values.compactMap { Session(context: context, events: $0) }
            .max { $0.state.beginning.time < $1.state.beginning.time }
            .flatMap { $0.state.finished == nil && !$0.state.isDeleted ? $0 : nil }
        if session != nil {
            finishedOn = nil
        } else if let was, let state = journals[was].flatMap(WorkoutState.init) {
            finishedOn = state.isDeleted ? nil : Stamp(now()).day
            lastFinish = state.ended
        }
    }

    public func perform(_ action: Action) {
        guard let event = session?.event(action, on: .watch, now: now()) else { return }
        do {
            try store.append([event])
        } catch {
            saveError = true
            return
        }
        journals[event.workout, default: []].append(event)
        let before = session!.state
        session!.merge([event])
        noticeChange(from: before)
        if session!.state.finished != nil { choose() }
        changed()
    }

    private func noticeChange(from before: WorkoutState?) {
        guard let state = session?.state else { return }
        guard let before, before.id == state.id else {
            taps.changed(now: now())
            // The Watch heard of this workout in the middle of a set.
            if let running = state.running { draftReps = state[running.ref.slot]?.usualReps ?? 0 }
            return
        }
        taps.note(before, state, now: now())
        if let running = state.running, running.ref != before.running?.ref { draftReps = state[running.ref.slot]?.usualReps ?? 0 }
    }

    /// Whether a button that moves the workout on should work. Not within a second of a screen change.
    /// - Parameter isFixing: "Fix last set" is open, which the clock doesn't change.
    public func allowsTap(isFixing: Bool = false) -> Bool {
        guard let state = session?.state else { return true }
        if isFixing { return taps.allows(state, now: now(), isFixing: true) }
        // "Bench done" also moves on by itself.
        let movedOn = state.completion.map { now().timeIntervalSince($0.at + Self.doneTime) } ?? -1
        return taps.allows(state, now: now()) && !(0..<TapGuard.pause).contains(movedOn)
    }

    /// How long "Bench done" shows.
    public static let doneTime: TimeInterval = 15

    /// The phone has started a workout that hasn't arrived yet.
    public func expectWorkout() { finishedOn = nil }

    /// For screens that change without an event, such as Next.
    public func screenChanged() { taps.changed(now: now()) }

    public func log(repsLeft: Int) {
        guard let state = session?.state, let running = state.running, let line = state[running.ref.slot] else { return }
        perform(.logged(running.ref, Performance(line.exercise, weight: line.weight, reps: draftReps, repsLeft: repsLeft,
                                                 start: running.start, end: now())))
    }

    public func startSet(timed: Bool) {
        guard let state = session?.state, let current = state.current, state.canStart(at: now()) else { return }
        perform(timed ? .started(current.ref, at: now()) : .enteredWithoutStart(current.ref))
    }

    public func finish() { perform(.finished(at: now(), byItself: false)) }

    public func checkForForgottenWorkout() {
        guard let state = session?.state, let end = state.endsByItself, now() >= end else { return }
        perform(.finished(at: state.lastEnd ?? state.beginning.time, byItself: true))
    }

    public func message() -> SyncMessage { SyncMessage(events: journals.values.flatMap { $0 }) }

    public func receive(_ message: SyncMessage) {
        let before = session?.state
        for (id, events) in message.events.byWorkout {
            let known = Set((journals[id] ?? []).map(\.id))
            let new = events.filter { !known.contains($0.id) }
            guard !new.isEmpty else { continue }
            // A workout that ended before this Watch heard of it is no use here.
            if known.isEmpty, WorkoutState(events).map({ $0.finished != nil || $0.isDeleted }) ?? true { continue }
            do {
                try store.append(new)
            } catch {
                saveError = true
                continue
            }
            journals[id, default: []] += new
        }
        let phone = message.phone.flatMap { $0.madeAt >= heardAt ? $0 : nil }
        if let phone {
            heardAt = phone.madeAt
            context = phone.context
            nextWorkout = phone.nextWorkout
            try? store.save(phone, as: "phone")
        }
        choose()
        noticeChange(from: before)
        if let phone { letGo(phone.saved) }
        changed()
    }

    /// Ended workouts are removed once the phone has saved every event made here.
    private func letGo(_ saved: [UUID: Int]) {
        for (id, events) in journals where id != session?.state.id {
            guard let state = WorkoutState(events), state.finished != nil || state.isDeleted,
                  let count = saved[id], count >= events.count(where: { $0.device == .watch }) else { continue }
            journals[id] = nil
            store.removeJournal(id)
        }
    }
}
