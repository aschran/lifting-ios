import Foundation
import Observation

/// Where the GitHub key is kept: the Keychain in the app.
public protocol KeyKeeper: AnyObject {
    var key: String? { get set }
}

/// Small things the phone remembers between launches.
public struct Memory: Codable, Equatable, Sendable {
    public var isSetUp = false
    public var settingsLoaded = false
    public var connection: GitHubLog.Connection?
    public var problem: LogProblem?
    /// Set when the settings file has a mistake or is missing.
    public var settingsProblem: String?
    /// Uploaded workouts that were then deleted by choice.
    var toDelete: [String] = []
    /// Ended by themselves, so the Watch may still say that it recorded them in Apple Health.
    var unrecorded: [UUID] = []
    /// What was last uploaded, by path.
    var uploaded: [String: String] = [:]
    /// Workouts with questions nobody has answered, oldest first.
    public internal(set) var leftover: [UUID] = []
    /// The finished workout whose next weights are still on screen.
    public internal(set) var nextTime: UUID?
    public var photoReminder = true
    public internal(set) var photosDue: CalendarDay?

    public init() {}
}

/// Everything the phone app does, without any screens.
@MainActor @Observable
public final class PhoneModel {
    public internal(set) var log: TrainingLog {
        didSet { coachCache = nil }
    }
    public private(set) var session: Session? {
        didSet { verdict = Verdict(session, now: now()) }
    }
    public private(set) var verdict = Verdict(nil, now: .distantPast)
    public private(set) var memory: Memory
    /// Shown when something couldn't be saved.
    public var saveError: String?
    public private(set) var unreadableFiles = 0
    /// Files in the private log that this version of the app can't read, or not completely.
    public private(set) var unreadableInLog = 0
    /// Its changes are among them, so they must not be replaced.
    @ObservationIgnored private var changesAreUnreadable = false
    public private(set) var isUploading = false

    // What is chosen on Today before Start.
    public private(set) var letter: Letter
    public private(set) var order: [Station] = []
    private var previousOrder: [Station]?
    public private(set) var cuts: [Program.Cut] = []
    /// Counts only on the day it was given.
    public var backHurts: Bool? {
        get { backAnswer.flatMap { $0.day == today ? $0.hurts : nil } }
        set { backAnswer = newValue.map { (today, $0) } }
    }
    private var backAnswer: (day: CalendarDay, hurts: Bool)?
    /// Whether today's workout was picked by hand, instead of being the next in order.
    @ObservationIgnored private var isChosen = false

    /// The reps shown while logging, on the phone and in the pop-up.
    public var draftReps = 0
    /// The pop-up's "Fix last set".
    public private(set) var popUpFix: PopUpFix?
    @ObservationIgnored private var taps = TapGuard()

    /// Called once for each workout that has just ended, and whether the Watch recorded it in Apple Health.
    @ObservationIgnored public var workoutEnded: (WorkoutFile, Bool) -> Void = { _, _ in }

    /// Called after everything that changes a workout or the plan.
    @ObservationIgnored public var changed: () -> Void = {}

    @ObservationIgnored private let store: FileStore
    @ObservationIgnored private let keys: any KeyKeeper
    @ObservationIgnored private let http: any HTTP
    @ObservationIgnored private let app: String
    @ObservationIgnored private let program: String
    @ObservationIgnored private let logic: Int
    @ObservationIgnored public let now: () -> Date
    /// When this phone last fetched what the log holds and it doesn't. Nothing is uploaded without that, so that
    /// another phone's changes, or those since an old backup, are never replaced.
    @ObservationIgnored private var checkedLog: Date?
    private var isUpToDate: Bool { checkedLog.map { abs(now().timeIntervalSince($0)) < 3600 } ?? false }
    /// The files can't be opened yet, because the phone hasn't been unlocked. Nothing may be saved over them.
    @ObservationIgnored public private(set) var isBlocked = false
    @ObservationIgnored private var digests: [String: String] = [:]
    @ObservationIgnored private var watchEvents: [UUID: Int] = [:]
    @ObservationIgnored private var lastJournal: UUID?
    /// Workouts the Watch last said it is holding.
    @ObservationIgnored private var watchHolds: Set<UUID> = []
    @ObservationIgnored private var coachCache: Coach?
    @ObservationIgnored private var planCache: (day: CalendarDay, letter: Letter, plan: WorkoutPlan)?

    public init(store: FileStore, keys: any KeyKeeper, http: any HTTP = Internet(), app: String,
                program: String = Program.version, logic: Int = Program.logicVersion, now: @escaping () -> Date = Date.init) {
        self.store = store
        self.keys = keys
        self.http = http
        self.app = app
        self.program = program
        self.logic = logic
        self.now = now
        let saved = store.workouts()
        var isBlocked = false
        func read<Value: Decodable>(_ type: Value.Type, _ name: String) -> Value? {
            do { return try store.read(type, from: name) } catch { isBlocked = true }
            return nil
        }
        log = TrainingLog(settings: read(Settings.self, "settings") ?? Settings(), workouts: saved.workouts,
                          changes: read([Change].self, "changes") ?? [], base: read(Checkpoint.self, "rules-start"))
        memory = read(Memory.self, "memory") ?? Memory()
        self.isBlocked = isBlocked
        unreadableFiles = saved.unreadable + store.unreadable
        letter = .a
        // The program or its logic changed with this version of the app: go on from where the old one left off.
        if let last = store.load(Checkpoint.self, from: "rules-now"), last.program != program || last.logic != logic {
            let base = last.updated()
            _ = trySaving { try store.save(base, as: "rules-start") }
            log.base = base
        }
        letter = log.coach.nextLetter
        resume()
        for workout in log.workouts { digests[GitHubLog.path(for: workout)] = Self.digest(workout) }
        if !log.changes.isEmpty { digests[GitHubLog.changesPath] = Self.digest(log.changes) }
        if let base = log.base { digests[GitHubLog.basePath] = Self.digest(base) }
        if let now = store.data(of: "rules-now") { digests[GitHubLog.nowPath] = Self.digest(now) }
        resetToday()
        if let state = session?.state, let running = state.running { draftReps = state[running.ref.slot]?.usualReps ?? 0 }
        verdict = Verdict(session, now: now())
    }

    /// Picks up a workout that was going on when the app was closed, or finished without its file.
    private func resume() {
        for id in store.journals().prefix(10) {
            let events = store.events(of: id)
            watchEvents[id] = events.count { $0.device == .watch }
            if lastJournal == nil { lastJournal = id }
            guard let state = WorkoutState(events), !state.isDeleted else { continue }
            let isLatest = !log.workouts.contains { $0.started.date > state.beginning.time }
            if state.isEmpty && session != nil { continue }
            if state.finished == nil, session == nil, isLatest || log[id] == nil {
                guard let all = reopen(state, old: events, new: []) else { continue }
                session = Session(context: log.context(before: Stamp(state.beginning.time)), events: all)
                continue
            }
            let file = state.file(app: app, now: state.lastEnd ?? state.beginning.time)
            // It may have been closed just before late sets from the Watch reached the file.
            let complete = log[id]?.adding(file) ?? file
            if complete != log[id] { save(complete) }
        }
    }

    // MARK: - Saving

    private func trySaving(_ what: () throws -> Void) -> Bool {
        guard !isBlocked else {
            saveError = "Unlock your phone, then try again."
            return false
        }
        do {
            try what()
            return true
        } catch {
            saveError = "The phone couldn't save that. Check that it has free space, then try again."
            return false
        }
    }

    private func save(_ workout: WorkoutFile) {
        guard trySaving({ try store.save(workout) }) else { return }
        log.save(workout)
        digests[GitHubLog.path(for: workout)] = Self.digest(workout)
        planCache = nil
    }

    private func add(_ change: Change) -> Bool {
        guard trySaving({ try store.save(log.changes + [change], as: "changes") }) else { return false }
        log.add(change)
        digests[GitHubLog.changesPath] = Self.digest(log.changes)
        planCache = nil
        return true
    }

    /// Kept up to date, because the old rules are gone once a new version of the app opens. Not during a
    /// workout, which is judged when it ends, and not before there is anything to judge.
    private func saveCheckpoint() {
        guard session == nil, !isBlocked else { return }
        guard !log.workouts.isEmpty || log.base != nil else {
            store.remove("rules-now")
            digests[GitHubLog.nowPath] = nil
            return
        }
        // A workout with open questions isn't settled, nor is one that ended by itself, because the Watch
        // may still have sets of it. New rules start before the first of those.
        var open = memory.leftover.compactMap { log[$0]?.started }
        if let last = log.workouts.last, last.endedByItself == true { open.append(last.started) }
        let checkpoint = if let first = open.min(), log.base.map({ first > $0.through }) ?? true {
            log.checkpoint(program: program, logic: logic, before: first)
        } else {
            log.checkpoint(program: program, logic: logic)
        }
        guard (try? store.save(checkpoint, as: "rules-now")) != nil else { return }
        digests[GitHubLog.nowPath] = Self.digest(checkpoint)
    }

    private func remember(_ change: (inout Memory) -> Void) {
        var new = memory
        change(&new)
        guard new != memory, trySaving({ try store.save(new, as: "memory") }) else { return }
        memory = new
    }

    /// Enough to notice that a file changed.
    static func digest(_ value: some Encodable) -> String {
        let data = (try? WorkoutFile.encoder.encode(value)) ?? Data()
        return digest(data)
    }

    static func digest(_ data: Data) -> String {
        String(data.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }, radix: 16)
    }

    // MARK: - Today

    /// The rules with everything saved so far.
    private var coach: Coach {
        if let coachCache { return coachCache }
        let coach = log.coach
        coachCache = coach
        return coach
    }

    public var today: CalendarDay { Stamp(now()).day }

    /// The chosen workout's plan.
    public var plan: WorkoutPlan {
        let day = today
        if let planCache, planCache.day == day, planCache.letter == letter { return planCache.plan }
        let plan = coach.plan(on: day, letter: letter)
        planCache = (day, letter, plan)
        return plan
    }

    public var nextLetter: Letter { coach.nextLetter }

    private func resetToday() {
        saveCheckpoint()
        letter = coach.nextLetter
        isChosen = false
        backHurts = nil
        resetList()
    }

    /// After something changed that may matter today. What was already chosen for today stays.
    private func updateToday() {
        saveCheckpoint()
        planCache = nil
        if !isChosen && letter != coach.nextLetter {
            letter = coach.nextLetter
            resetList()
        } else if Set(Station.usualOrder(for: plan)) != Set(order) {
            resetList()
        }
    }

    private func resetList() {
        planCache = nil
        order = Station.usualOrder(for: plan)
        previousOrder = nil
        cuts = []
    }

    public func choose(_ letter: Letter) {
        self.letter = letter
        isChosen = true
        resetList()
        changed()
    }

    private func beginning() -> [Event] {
        let id = UUID(), now = now()
        let start = Event(workout: id, at: now, device: .phone, .began(Beginning(
            plan: plan, day: today, time: now, order: order, backHurts: plan.asksAboutBack ? backHurts : nil)))
        guard !cuts.isEmpty, let state = WorkoutState([start]) else { return [start] }
        let refs = state.cuts.filter { cuts.contains($0.cut) }.flatMap(\.sets)
        return [start, Event(workout: id, at: now + 0.001, device: .phone, .skipped(refs, .shortOnTime))]
    }

    /// Today's list as a workout that hasn't started, for its times and its order.
    public var preview: WorkoutState { WorkoutState(beginning())! }

    public func reorderToday(_ new: [Station]) {
        if previousOrder == nil || OrderWarning.broken(in: order).isEmpty { previousOrder = order }
        order = new
    }

    public var canPutTodayBack: Bool { previousOrder != nil && !OrderWarning.broken(in: order).isEmpty }

    public func putTodayBack() {
        guard let previousOrder else { return }
        order = previousOrder
        self.previousOrder = nil
    }

    public func cutToday(_ cut: Program.Cut) { cuts.append(cut) }
    public func undoCuts() { cuts = [] }

    public func start() {
        guard session == nil else { return }
        settleRecordings()
        // The day may have changed since the list was shown, and an exercise with it.
        planCache = nil
        if Set(Station.usualOrder(for: plan)) != Set(order) { resetList() }
        let events = beginning()
        guard trySaving({ try store.append(events) }) else { return }
        session = Session(context: log.context(before: Stamp(events[0].at)), events: events)
        lastJournal = session?.state.id
        remember { $0.nextTime = nil }
        previousOrder = nil
        changed()
    }

    // MARK: - During a workout

    /// Saves what happened, then shows it.
    public func perform(_ action: Action) {
        guard let event = session?.event(action, on: .phone, now: now()),
              trySaving({ try store.append([event]) }) else { return }
        let before = session!.state
        session!.merge([event])
        noticeChange(from: before)
        settle()
        changed()
    }

    private func noticeChange(from before: WorkoutState) {
        guard let state = session?.state else { return }
        taps.note(before, state, now: now())
        if let running = state.running, running.ref != before.running?.ref || before.running == nil {
            draftReps = state[running.ref.slot]?.usualReps ?? 0
        }
        if before.phase != state.phase { popUpFix = nil }
    }

    /// Whether a button that moves the workout on should work. Not within a second of a screen change.
    public func allowsTap() -> Bool { session.map { taps.allows($0.state, now: now()) } ?? true }
    public func allowsTapInPopUp() -> Bool { session.map { taps.allows($0.state, now: now(), isFixing: popUpFix != nil) } ?? true }

    public func startFixInPopUp() {
        guard let ref = session?.state.lastLogged, let done = session?.state.set(ref)?.performance else { return }
        popUpFix = PopUpFix(ref: ref, reps: done.reps, repsLeft: done.repsLeft)
        taps.changed(now: now())
        changed()
    }

    public func changePopUpReps(by step: Int) {
        if popUpFix != nil { popUpFix!.reps = max(0, popUpFix!.reps + step) } else { draftReps = max(0, draftReps + step) }
        changed()
    }

    public func fixInPopUp(repsLeft: Int) {
        guard let fix = popUpFix, let done = session?.state.set(fix.ref)?.performance else { return }
        popUpFix = nil
        perform(.corrected(fix.ref, weight: done.weight, reps: fix.reps, repsLeft: repsLeft))
        taps.changed(now: now())
    }

    /// Logs the set being done.
    public func log(repsLeft: Int) {
        guard let state = session?.state, let running = state.running, let line = state[running.ref.slot] else { return }
        perform(.logged(running.ref, Performance(line.exercise, weight: line.weight, reps: draftReps, repsLeft: repsLeft,
                                                 start: running.start, end: now())))
    }

    /// Start, or "Already did it".
    public func startSet(timed: Bool) {
        guard let state = session?.state, let current = state.current, state.canStart(at: now()) else { return }
        perform(timed ? .started(current.ref, at: now()) : .enteredWithoutStart(current.ref))
    }

    /// Finishing on the phone accepts the answers shown.
    public func finish() {
        guard let session else { return }
        if session.state.skipFourthSets == nil, session.questions(now: now()).contains(where: {
            if case .fourthSets = $0 { true } else { false }
        }) {
            perform(.answeredFourthSets(skip: false))
        }
        perform(.finished(at: now(), byItself: false))
    }

    /// Ends a forgotten workout. Call it now and then, and when the app opens.
    public func checkForForgottenWorkout() {
        guard let state = session?.state, let end = state.endsByItself, now() >= end else { return }
        perform(.finished(at: state.lastEnd ?? state.beginning.time, byItself: true))
    }

    /// Moves a workout that has ended from its journal to its file.
    private func settle() {
        guard let session, session.state.finished != nil || session.state.isDeleted else { return }
        let state = session.state
        if state.isDeleted {
            // The machine's weights are still true.
            for answer in state.nextWeights {
                guard let real = answer.real else { continue }
                _ = add(Change(at: Stamp(answer.at), .nextWeight(answer.exercise, guess: answer.guess, real: real)))
            }
            let path = GitHubLog.path(for: state.file(app: app, now: now()))
            if memory.uploaded[path] != nil {
                remember {
                    $0.uploaded[path] = nil
                    $0.toDelete.append(path)
                }
            }
        } else {
            guard keep(session, as: state.file(app: app, now: now())) else { return }
        }
        self.session = nil
        resetToday()
    }

    /// Saves a workout that has ended, and what is still to be asked or shown about it.
    private func keep(_ session: Session, as file: WorkoutFile) -> Bool {
        let state = session.state, isNew = log[file.id] == nil
        save(file)
        guard log[file.id] == file else { return false }
        guard isNew else { return true }
        let finisher = session.events.last { if case .finished = $0.action { true } else { false } }
        let isLeftOver = (finisher?.device == .watch || state.finishedByItself) && !session.questions(now: now()).isEmpty
        remember { memory in
            memory.leftover.removeAll { log[$0]?.workout == file.workout }
            if isLeftOver { memory.leftover.append(file.id) }
            memory.nextTime = file.id
        }
        if state.finishedByItself && !state.isRecordedByWatch {
            remember { $0.unrecorded.append(file.id) }
        } else {
            workoutEnded(file, state.isRecordedByWatch)
        }
        return true
    }

    /// The Watch has been heard since, or another workout starts, so it is clear who recorded the last one.
    private func settleRecordings() {
        for id in memory.unrecorded {
            remember { $0.unrecorded.removeAll { $0 == id } }
            guard let file = log[id] else { continue }
            workoutEnded(file, WorkoutState(store.events(of: id))?.isRecordedByWatch ?? false)
        }
    }

    public func closeNextTime() { remember { $0.nextTime = nil } }

    // MARK: - The Watch

    public func message() -> SyncMessage {
        let id = session?.state.id ?? lastJournal
        var events = session?.events ?? id.map(store.events) ?? []
        // How older ones ended, if the Watch missed that.
        for held in watchHolds where held != id { events += store.events(of: held) }
        return SyncMessage(phone: .init(context: session?.context ?? RulesContext(), nextWorkout: letter.title, saved: watchEvents,
                                         madeAt: now()),
                           events: events)
    }

    public func receive(_ message: SyncMessage) {
        var isNew = false
        watchHolds = Set(message.events.map(\.workout))
        for (id, events) in message.events.byWorkout {
            let old = session?.state.id == id ? session!.events : store.events(of: id)
            let known = Set(old.map(\.id))
            let new = events.filter { !known.contains($0.id) }
            watchEvents[id] = old.count { $0.device == .watch }
            guard !new.isEmpty, trySaving({ try store.append(new) }) else { continue }
            isNew = true
            watchEvents[id] = (old + new).count { $0.device == .watch }
            if session?.state.id == id {
                let before = session!.state
                session!.merge(new)
                noticeChange(from: before)
                settle()
            } else {
                addLate(new, to: old)
            }
        }
        settleRecordings()
        if isNew { changed() }
    }

    /// A saved workout is going on again. What was corrected in its file becomes part of its events.
    /// - Returns: all its events, or `nil` if they couldn't be saved.
    private func reopen(_ state: WorkoutState, old: [Event], new: [Event]) -> [Event]? {
        guard let saved = log[state.id] else { return old + new }
        let before = WorkoutState(old)?.file(app: saved.app, now: now())
        var time = max(now(), (old + new).map(\.at).max() ?? now())
        var corrections: [Event] = []
        func add(_ action: Action) {
            time += 0.001
            corrections.append(Event(workout: state.id, at: time, device: .phone, action))
        }
        for record in saved.exercises {
            for set in record.sets {
                let was = before?[record.slot]?.sets.first { $0.number == set.number }, ref = SetRef(record.slot, set.number)
                if set.isDone, let weight = set.weight, let reps = set.reps,
                   (was?.weight, was?.reps) != (weight, reps) || was?.repsLeft != set.repsLeft {
                    add(.corrected(ref, weight: weight, reps: reps, repsLeft: set.repsLeft))
                }
                if set.note != was?.note { add(.noted(ref, set.note ?? "")) }
            }
        }
        guard corrections.isEmpty || trySaving({ try store.append(corrections) }) else { return nil }
        removeFile(state.id)
        return old + new + corrections
    }

    private func removeFile(_ id: UUID) {
        store.removeWorkout(id)
        log = TrainingLog(settings: log.settings, workouts: log.workouts.filter { $0.id != id }, changes: log.changes, base: log.base)
    }

    /// Events from the Watch for a workout that isn't open here.
    private func addLate(_ new: [Event], to old: [Event]) {
        guard let state = WorkoutState(old + new), !state.isDeleted else { return }
        if state.finished == nil && session == nil {
            // The phone thought it was forgotten, but the Watch was still going.
            guard let events = reopen(state, old: old, new: new) else { return }
            session = Session(context: log.context(before: Stamp(state.beginning.time)), events: events)
            lastJournal = state.id
            if let running = state.running { draftReps = state[running.ref.slot]?.usualReps ?? 0 }
            remember { $0.nextTime = nil }
            resetToday()
            return
        }
        var new = new
        if state.finished == nil {
            // Another workout has started since, so this one is over. Say so, or the Watch would show it again.
            let end = Event(workout: state.id, at: max(now(), ((old + new).map(\.at).max() ?? now()) + 0.001), device: .phone,
                            .finished(at: state.lastEnd ?? state.beginning.time, byItself: false))
            guard trySaving({ try store.append([end]) }) else { return }
            new.append(end)
        }
        var file = state.file(app: app, now: state.lastEnd ?? state.beginning.time)
        if let saved = log[state.id], let before = WorkoutState(old)?.file(app: saved.app, now: now()), saved != before {
            // It was corrected here since, so take only what is new.
            var merged = saved
            // Places in the workout shift when an earlier set turns up, which isn't a change to the set.
            func placeless(_ set: SetRecord?) -> SetRecord? {
                var set = set
                set?.order = nil
                return set
            }
            for record in file.exercises {
                for set in record.sets where placeless(before[record.slot]?.sets.first { $0.number == set.number }) != placeless(set) {
                    // A set that was corrected here after the workout stays as it was corrected.
                    if let here = saved[record.slot]?.sets.first(where: { $0.number == set.number }), here.isDone,
                       placeless(here) != placeless(before[record.slot]?.sets.first { $0.number == set.number }) { continue }
                    merged[record.slot]?.sets.removeAll { $0.number == set.number }
                    merged[record.slot]?.sets.append(set)
                    merged[record.slot]?.sets.sort { $0.number < $1.number }
                }
                for set in record.sets {
                    guard let index = merged[record.slot]?.sets.firstIndex(where: { $0.number == set.number }) else { continue }
                    merged[record.slot]!.sets[index].order = set.order
                }
                if let old = saved[record.slot] { merged[record.slot]?.settleAnswers(before: old) }
            }
            merged.ended = max(saved.ended, file.ended)
            file = merged.adding(file)
        }
        if let ended = Session(context: log.context(before: file.started), events: old + new) { _ = keep(ended, as: file) }
        updateSessionContext()
        if session == nil { updateToday() }
    }

    // MARK: - Weights

    /// For My weights and Next time.
    public func nextWeight(_ slot: Slot, _ exercise: Exercise) -> Prescription? {
        coach.plan(for: slot, on: today).prescription(for: exercise)
    }

    /// The weight an exercise stands at, on hold or not, before any lighter comeback. `nil` if never found.
    public func savedWeight(_ slot: Slot, _ exercise: Exercise) -> Double? { coach.savedWeight(slot, exercise) }

    /// Whether the replacement is used because bodyweight was too hard. Setting a weight brings the exercise back.
    public func isTooHard(_ slot: Slot, _ exercise: Exercise) -> Bool {
        coach.isTooHard(slot) && Program.rules(for: slot).exercise == exercise
    }

    /// Counts today if that exercise hasn't started, otherwise next time.
    /// - Returns: whether it counts today.
    @discardableResult
    public func setWeight(_ weight: Double, _ slot: Slot, _ exercise: Exercise) -> Bool {
        guard let state = session?.state else {
            if add(Change(at: Stamp(now()), .weight(slot, exercise, weight))) { refreshToday() }
            return true
        }
        let countsToday = state.isUntouched(slot, exercise) && state[slot]?.plan.prescription(for: exercise) != nil
        let start = Stamp(state.beginning.time)
        guard add(Change(at: countsToday ? Stamp(start.date - 1) : Stamp(max(now(), start.date + 1)),
                         .weight(slot, exercise, weight))) else { return false }
        updateSessionContext()
        if countsToday { replan([slot]) }
        changed()
        return countsToday
    }

    private func refreshToday() {
        updateToday()
        changed()
    }

    private func updateSessionContext() {
        guard let old = session else { return }
        session = Session(context: log.context(before: Stamp(old.state.beginning.time)), events: old.events)
    }

    /// Updates exercises that haven't started, after a weight or an old workout was changed.
    private func replan(_ slots: [Slot]) {
        guard let session else { return }
        let coach = session.context.coach(adding: [])
        for slot in slots {
            guard let line = session.state[slot] else { continue }
            let new = coach.plan(for: slot, on: session.state.beginning.day)
            let isDifferent = [line.plan.prescription, line.plan.replacement].compactMap { $0 }.contains { old in
                session.state.isUntouched(slot, old.exercise) && new.prescription(for: old.exercise).map { $0 != old } ?? false
            }
            if isDifferent { perform(.replanned(new)) }
        }
    }

    // MARK: - Correcting old workouts

    /// - Returns: whether it changed what comes next.
    @discardableResult
    public func edit(_ workout: UUID, _ slot: Slot, _ change: (inout ExerciseRecord) -> Void) -> Bool {
        let before = coach
        var new = log
        new.edit(workout, slot, change)
        guard new != log, let file = new[workout] else { return false }
        save(file)
        let after = coach
        let isDifferent = Program.slots.contains {
            before.plan(for: $0.slot, on: today).prescription?.target != after.plan(for: $0.slot, on: today).prescription?.target
        }
        if session != nil {
            updateSessionContext()
            replan(session!.state.lines.map(\.slot))
            changed()
        } else {
            refreshToday()
        }
        return isDifferent
    }

    public func correct(_ workout: UUID, _ slot: Slot, _ number: Int, weight: Double?, reps: Int?, repsLeft: Int?, note: String) -> Bool {
        edit(workout, slot) { record in
            guard let index = record.sets.firstIndex(where: { $0.number == number }) else { return }
            if record.sets[index].isDone {
                record.sets[index].weight = weight
                record.sets[index].reps = reps
                record.sets[index].repsLeft = repsLeft
            }
            let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
            record.sets[index].note = note.isEmpty ? nil : note
        }
    }

    /// Answers to questions left from an earlier workout.
    public func answerFourthSets(_ workout: UUID, skip: Bool) {
        guard var file = log[workout] else { return }
        file.skipFourthSets = skip
        file.skipFourthSetsSince = today > file.day ? today : nil
        save(file)
        refreshToday()
    }

    public func closeLeftover(_ workout: UUID) {
        remember { $0.leftover.removeAll { $0 == workout } }
        saveCheckpoint()
    }

    // MARK: - Back pain and photos

    public struct BackAdvice: Equatable, Sendable {
        /// Exercises on a four-week break, and when it ends.
        public var breaks: [(Exercise, CalendarDay)]
        public static func == (a: Self, b: Self) -> Bool {
            a.breaks.map(\.0) == b.breaks.map(\.0) && a.breaks.map(\.1) == b.breaks.map(\.1)
        }
    }

    /// The four-week breaks going on now.
    public var backBreaks: BackAdvice {
        let coach = coach
        return BackAdvice(breaks: [Slot.squat, .hipExtension].compactMap { slot in
            coach.plan(for: slot, on: today).returns.map { (Program.rules(for: slot).exercise, $0) }
        })
    }

    public func reportBackPain(daysAgo: Int) {
        guard add(Change(at: Stamp(now()), .backPain(began: today + -daysAgo))) else { return }
        backHurts = nil
        updateToday()
        changed()
    }

    /// Two "No" answers in a row end the questions.
    public var photosAreDue: Bool {
        memory.isSetUp && memory.photoReminder && memory.photosDue.map { $0 <= today } ?? true
    }

    public func photosTaken() { remember { $0.photosDue = today + 91 } }
    public func photosNextWeek() { remember { $0.photosDue = today + 7 } }
    public func setPhotoReminder(_ on: Bool) { remember { $0.photoReminder = on } }
    public func finishSetUp() { remember { $0.isSetUp = true } }

    // MARK: - The private log

    public var hasKey: Bool { keys.key != nil && memory.connection != nil }

    /// Workouts not yet in the log. They are always safe on the phone.
    public var waiting: Int { log.workouts.count { isWaiting(GitHubLog.path(for: $0)) } }
    private func isWaiting(_ path: String) -> Bool { digests[path] != memory.uploaded[path] }

    public var keyEndsSoon: Bool { memory.connection?.ends.map { $0 < now() + 14 * 86400 } ?? false }

    /// Tries a key, then loads starting weights and past workouts, and uploads what is waiting.
    public func connect(_ key: String) async -> Bool {
        let github = GitHubLog(key: key, http: http)
        do {
            let connection = try await github.connect()
            keys.key = key.trimmingCharacters(in: .whitespacesAndNewlines)
            remember {
                $0.connection = connection
                $0.problem = nil
            }
            checkedLog = nil
        } catch {
            remember { $0.problem = error as? LogProblem ?? .other("Something went wrong.") }
            return false
        }
        await upload()
        return true
    }

    /// Brings starting weights and earlier workouts from the log. Everything is read before anything changes,
    /// so a dropped connection leaves nothing half done, and the next upload tries again.
    private func load(_ github: GitHubLog, _ connection: GitHubLog.Connection) async throws {
        // Until the first workout, the weights file may still change.
        let needsSettings = !memory.settingsLoaded || log.workouts.isEmpty && session == nil
        guard needsSettings || !isUpToDate else { return }
        let settingsData = needsSettings ? try await github.read(GitHubLog.settingsPath, connection) : nil
        var found = Found()
        let needsHistory = !isUpToDate
        if needsHistory {
            let known = Set(log.workouts.map(GitHubLog.path) + memory.toDelete)
            for path in try await github.list(GitHubLog.workoutsPath, connection) where path.hasSuffix(".json") && !known.contains(path) {
                guard let data = try await github.read(path, connection) else { continue }
                if let workout = try? JSONDecoder().decode(WorkoutFile.self, from: data) {
                    found.workouts.append((path, data, workout))
                } else {
                    found.unreadable += 1
                }
            }
            found.changes = try await github.read(GitHubLog.changesPath, connection)
            found.base = try await github.read(GitHubLog.basePath, connection)
            found.now = try await github.read(GitHubLog.nowPath, connection)
        }

        // What this phone uploaded itself says nothing about workouts done elsewhere with the settings.
        let isOwnBase = found.base.map { Self.digest($0) == memory.uploaded[GitHubLog.basePath] } ?? true
        if needsHistory { guard restore(found) else { return } }
        if needsSettings { adopt(settingsData, isLate: found.workouts.isEmpty && isOwnBase) }
        updateSessionContext()
        if session == nil { updateToday() }
        changed()
    }

    /// `nil` for something written by a newer app, or with a mistake in it.
    private struct Readable<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }

    private struct Found {
        var workouts: [(path: String, data: Data, workout: WorkoutFile)] = []
        var changes: Data?, base: Data?, now: Data?
        var unreadable = 0
    }

    /// Adds what the log holds and this phone doesn't: on a new phone, after an old backup, or when going back
    /// to an earlier phone.
    private func restore(_ found: Found) -> Bool {
        func decode<Value: Decodable>(_ type: Value.Type, _ data: Data?) -> Value? {
            data.flatMap { try? JSONDecoder().decode(type, from: $0) }
        }
        for file in found.workouts where log[file.workout.id] == nil && file.workout.id != session?.state.id {
            save(file.workout)
            guard log[file.workout.id] != nil else { return false }
        }
        // Whatever can be read counts, but a file with something unknown in it stays as it is.
        let entries = decode([Readable<Change>].self, found.changes)
        changesAreUnreadable = found.changes != nil && entries?.allSatisfy { $0.value != nil } != true
        unreadableInLog = found.unreadable + (changesAreUnreadable ? 1 : 0)
        guard merge(changes: (entries ?? []).compactMap(\.value)) else { return false }

        // The rules go on from the latest checkpoint. The running one only matters if it was made by other rules.
        var candidates = [log.base, decode(Checkpoint.self, found.base)].compactMap { $0 }
        if let last = decode(Checkpoint.self, found.now), last.program != program || last.logic != logic {
            candidates.append(last.updated())
        }
        if let latest = candidates.max(by: { $0.through < $1.through }), latest != log.base {
            guard trySaving({ try store.save(latest, as: "rules-start") }) else { return false }
            log.base = latest
            digests[GitHubLog.basePath] = Self.digest(latest)
        }
        remember { memory in
            for file in found.workouts { memory.uploaded[file.path] = Self.digest(file.data) }
            if let base = found.base { memory.uploaded[GitHubLog.basePath] = Self.digest(base) }
            if let changes = found.changes, !changesAreUnreadable { memory.uploaded[GitHubLog.changesPath] = Self.digest(changes) }
            if let now = found.now { memory.uploaded[GitHubLog.nowPath] = Self.digest(now) }
        }
        checkedLog = now()
        return true
    }

    /// Adds changes made on another phone.
    private func merge(changes other: [Change]) -> Bool {
        let known = Set(log.changes.map(\.id)), new = other.filter { !known.contains($0.id) }
        guard !new.isEmpty else { return true }
        let all = (log.changes + new).enumerated().sorted { ($0.element.at, $0.offset) < ($1.element.at, $1.offset) }.map(\.element)
        guard trySaving({ try store.save(all, as: "changes") }) else { return false }
        log = TrainingLog(settings: log.settings, workouts: log.workouts, changes: all, base: log.base)
        digests[GitHubLog.changesPath] = Self.digest(all)
        return true
    }

    /// - Parameter isLate: the workouts so far were done without these settings.
    private func adopt(_ data: Data?, isLate: Bool) {
        guard let data else {
            if !memory.settingsLoaded { remember { $0.settingsProblem = "There's no weights file yet." } }
            return
        }
        do {
            let settings = try SettingsFile.read(data)
            if isLate && !memory.settingsLoaded && (!log.workouts.isEmpty || session != nil) {
                var base = if let session {
                    log.checkpoint(program: program, logic: logic, before: Stamp(session.state.beginning.time))
                } else {
                    log.checkpoint(program: program, logic: logic)
                }
                base.coach = base.coach.adopting(settings)
                try store.save(base, as: "rules-start")
                log.base = base
                digests[GitHubLog.basePath] = Self.digest(base)
            }
            try store.save(settings, as: "settings")
            log.settings = settings
            remember {
                $0.settingsLoaded = true
                $0.settingsProblem = nil
            }
        } catch let mistake as SettingsFile.Mistake {
            remember { $0.settingsProblem = "The weights file has a mistake. \(mistake)" }
        } catch {
            saveError = "The phone couldn't save your weights. Check that it has free space, then connect again."
        }
    }

    public func disconnect() {
        keys.key = nil
        remember {
            $0.connection = nil
            $0.problem = nil
        }
    }

    /// Uploads whatever is waiting. Safe to call at any time.
    public func upload() async {
        guard !isUploading, let key = keys.key, let connection = memory.connection else { return }
        isUploading = true
        defer { isUploading = false }
        let github = GitHubLog(key: key, http: http)
        do {
            try await load(github, connection)
            guard isUpToDate else { return }
            for path in memory.toDelete {
                try await github.delete(path, message: "Deleted workout", connection)
                remember { $0.toDelete.removeAll { $0 == path } }
            }
            // Again until nothing is waiting, because something may change meanwhile.
            var last: (path: String, digest: String)?
            while let next = nextUpload() {
                // The same thing twice in a row would go on for ever.
                let digest = Self.digest(next.data)
                if let last, last == (next.path, digest) { break }
                last = (next.path, digest)
                try await github.write(next.data, to: next.path, message: next.message, connection)
                remember {
                    $0.uploaded[next.path] = Self.digest(next.data)
                    $0.problem = nil
                }
                guard memory.uploaded[next.path] == Self.digest(next.data) else { return }
            }
            remember { $0.problem = nil }
        } catch {
            remember { $0.problem = error as? LogProblem ?? .other("Something went wrong. The app will try again.") }
        }
    }

    private func nextUpload() -> (path: String, data: Data, message: String)? {
        if let workout = log.workouts.first(where: { isWaiting(GitHubLog.path(for: $0)) }),
           let data = try? WorkoutFile.encoder.encode(workout) {
            return (GitHubLog.path(for: workout), data, "Workout \(workout.workout.rawValue), \(workout.day)")
        }
        if isWaiting(GitHubLog.changesPath), !changesAreUnreadable, !log.changes.isEmpty, let data = try? WorkoutFile.encoder.encode(log.changes) {
            return (GitHubLog.changesPath, data, "Weights and reports")
        }
        if isWaiting(GitHubLog.basePath), let base = log.base, let data = try? WorkoutFile.encoder.encode(base) {
            return (GitHubLog.basePath, data, "Start of new rules")
        }
        // Last, because it covers everything before it.
        if isWaiting(GitHubLog.nowPath), let data = store.data(of: "rules-now") {
            return (GitHubLog.nowPath, data, "Where the rules stand")
        }
        return nil
    }
}
