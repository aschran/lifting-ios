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
    public private(set) var log: TrainingLog {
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
    public private(set) var isUploading = false

    // What is chosen on Today before Start.
    public private(set) var letter: Letter
    public private(set) var order: [Station] = []
    private var previousOrder: [Station]?
    public private(set) var cuts: [Program.Cut] = []
    public var backHurts: Bool?

    /// The reps shown while logging, on the phone and in the pop-up.
    public var draftReps = 0
    /// The pop-up's "Fix last set".
    public private(set) var popUpFix: PopUpFix?
    @ObservationIgnored private var taps = TapGuard()

    /// Called after everything that changes a workout or the plan.
    @ObservationIgnored public var changed: () -> Void = {}

    @ObservationIgnored private let store: FileStore
    @ObservationIgnored private let keys: any KeyKeeper
    @ObservationIgnored private let http: any HTTP
    @ObservationIgnored private let app: String
    @ObservationIgnored private let program: String
    @ObservationIgnored private let logic: Int
    @ObservationIgnored public let now: () -> Date
    @ObservationIgnored private var digests: [String: String] = [:]
    @ObservationIgnored private var watchEvents: [UUID: Int] = [:]
    @ObservationIgnored private var lastJournal: UUID?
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
        let settings = store.load(Settings.self, from: "settings") ?? Settings()
        log = TrainingLog(settings: settings, workouts: saved.workouts, changes: store.load([Change].self, from: "changes") ?? [],
                          base: store.load(Checkpoint.self, from: "rules-start"))
        memory = store.load(Memory.self, from: "memory") ?? Memory()
        unreadableFiles = saved.unreadable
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
        saveCheckpoint()
        resetToday()
        if let state = session?.state, let running = state.running { draftReps = state[running.ref.slot]?.usualReps ?? 0 }
        verdict = Verdict(session, now: now())
    }

    /// Picks up a workout that was going on when the app was closed, or finished without its file.
    private func resume() {
        for id in store.journals().prefix(10) {
            let events = store.events(of: id)
            watchEvents[id] = events.count { $0.device == .watch }
            guard let state = WorkoutState(events), !state.isDeleted else { continue }
            if lastJournal == nil { lastJournal = id }
            if state.finished == nil {
                if session == nil, log[id] == nil {
                    session = Session(context: log.context(before: Stamp(state.beginning.time)), events: events)
                }
            } else if log[id] == nil {
                save(state.file(app: app, now: now()))
            }
        }
    }

    // MARK: - Saving

    private func trySaving(_ what: () throws -> Void) -> Bool {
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
    /// workout, which is judged when it ends.
    private func saveCheckpoint() {
        guard session == nil else { return }
        let checkpoint = log.checkpoint(program: program, logic: logic, now: Stamp(now()))
        try? store.save(checkpoint, as: "rules-now")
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
        backHurts = nil
        resetList()
    }

    private func resetList() {
        planCache = nil
        order = Station.usualOrder(for: plan)
        previousOrder = nil
        cuts = []
    }

    public func choose(_ letter: Letter) {
        self.letter = letter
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
        // The day may have changed since the list was shown.
        let oldPlan = plan
        planCache = nil
        if plan != oldPlan, Set(Station.usualOrder(for: plan)) != Set(order) { resetList() }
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
        perform(state.isEmpty ? .deleted : .finished(at: state.lastEnd ?? state.beginning.time, byItself: true))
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
        } else {
            let questions = session.questions(now: now())
            save(state.file(app: app, now: now()))
            guard log[state.id] != nil else { return }
            let finisher = session.events.last { if case .finished = $0.action { true } else { false } }
            let isLeftOver = finisher?.device == .watch || state.finishedByItself
            let done = state.beginning.plan.letter
            remember { memory in
                memory.leftover.removeAll { log[$0]?.workout == done }
                if isLeftOver && !questions.isEmpty { memory.leftover.append(state.id) }
                memory.nextTime = state.id
            }
        }
        self.session = nil
        resetToday()
    }

    public func closeNextTime() { remember { $0.nextTime = nil } }

    // MARK: - The Watch

    public func message() -> SyncMessage {
        let id = session?.state.id ?? lastJournal
        let events = session?.events ?? id.map(store.events) ?? []
        return SyncMessage(phone: .init(context: session?.context ?? RulesContext(), nextWorkout: letter.title, saved: watchEvents,
                                         madeAt: now()),
                           events: events)
    }

    public func receive(_ message: SyncMessage) {
        var isNew = false
        for (id, events) in message.events.byWorkout {
            let old = session?.state.id == id ? session!.events : store.events(of: id)
            let known = Set(old.map(\.id))
            let new = events.filter { !known.contains($0.id) }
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
        if isNew { changed() }
    }

    /// Events from the Watch for a workout that isn't open here.
    private func addLate(_ new: [Event], to old: [Event]) {
        guard let state = WorkoutState(old + new), !state.isDeleted else { return }
        if state.finished == nil && session == nil {
            // The phone thought it was forgotten, but the Watch was still going.
            if log[state.id] != nil {
                store.removeWorkout(state.id)
                log = TrainingLog(settings: log.settings, workouts: log.workouts.filter { $0.id != state.id }, changes: log.changes,
                                  base: log.base)
            }
            session = Session(context: log.context(before: Stamp(state.beginning.time)), events: old + new)
            lastJournal = state.id
            remember { $0.nextTime = nil }
            resetToday()
            return
        }
        var file = state.file(app: app, now: state.lastEnd ?? state.beginning.time)
        if let saved = log[state.id], let before = WorkoutState(old)?.file(app: saved.app, now: now()), saved != before {
            // It was corrected here since, so take only what is new.
            var merged = saved
            for record in file.exercises {
                for set in record.sets where before[record.slot]?.sets.first(where: { $0.number == set.number }) != set {
                    merged[record.slot]?.sets.removeAll { $0.number == set.number }
                    merged[record.slot]?.sets.append(set)
                    merged[record.slot]?.sets.sort { $0.number < $1.number }
                }
                merged[record.slot]?.settleAnswers()
            }
            merged.ended = max(saved.ended, file.ended)
            file = merged
        }
        save(file)
        resetToday()
    }

    // MARK: - Weights

    /// For My weights and Next time.
    public func nextWeight(_ slot: Slot, _ exercise: Exercise) -> Prescription? {
        coach.plan(for: slot, on: today).prescription(for: exercise)
    }

    /// The weight an exercise stands at, on hold or not, before any lighter comeback. `nil` if never found.
    public func savedWeight(_ slot: Slot, _ exercise: Exercise) -> Double? { coach.savedWeight(slot, exercise) }

    /// Counts today if that exercise hasn't started, otherwise next time.
    /// - Returns: whether it counts today.
    @discardableResult
    public func setWeight(_ weight: Double, _ slot: Slot, _ exercise: Exercise) -> Bool {
        guard let state = session?.state else {
            if add(Change(at: Stamp(now()), .weight(slot, exercise, weight))) { refreshToday() }
            return true
        }
        let line = state[slot]
        let countsToday = line.map {
            !$0.isStarted && $0.exercise == exercise && !$0.switched && state.running?.ref.slot != slot
        } ?? false
        let start = Stamp(state.beginning.time)
        guard add(Change(at: countsToday ? Stamp(start.date - 1) : Stamp(max(now(), start.date + 1)),
                         .weight(slot, exercise, weight))) else { return false }
        updateSessionContext()
        if countsToday { replan([slot]) }
        changed()
        return countsToday
    }

    private func refreshToday() {
        saveCheckpoint()
        planCache = nil
        let usual = Station.usualOrder(for: plan)
        if Set(usual) != Set(order) { resetList() }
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
            guard let line = session.state[slot], !line.isStarted, !line.switched else { continue }
            let new = coach.plan(for: slot, on: session.state.beginning.day)
            if new != line.plan { perform(.replanned(new)) }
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
        save(file)
        refreshToday()
    }

    public func closeLeftover(_ workout: UUID) {
        remember { $0.leftover.removeAll { $0 == workout } }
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
        resetToday()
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
            try await load(github, connection)
        } catch {
            remember { $0.problem = error as? LogProblem ?? .other("Something went wrong.") }
            return false
        }
        await upload()
        return true
    }

    private func load(_ github: GitHubLog, _ connection: GitHubLog.Connection) async throws {
        if !memory.settingsLoaded {
            if let data = try await github.read(GitHubLog.settingsPath, connection) {
                do {
                    let settings = try SettingsFile.read(data)
                    guard trySaving({ try store.save(settings, as: "settings") }) else { return }
                    if !log.workouts.isEmpty || session != nil {
                        // Too late to start with them, so they count from here.
                        var base = log.checkpoint(program: program, logic: logic, now: Stamp(session?.state.beginning.time.addingTimeInterval(-1) ?? now()))
                        base.coach = base.coach.adopting(settings)
                        try store.save(base, as: "rules-start")
                        log.base = base
                        digests[GitHubLog.basePath] = Self.digest(base)
                    }
                    log.settings = settings
                    remember {
                        $0.settingsLoaded = true
                        $0.settingsProblem = nil
                    }
                } catch {
                    remember { $0.settingsProblem = "The weights file has a mistake. \(error)" }
                }
            } else {
                remember { $0.settingsProblem = "There's no weights file yet." }
            }
        }
        if log.workouts.isEmpty && session == nil { try await restore(github, connection) }
        updateSessionContext()
        if session == nil { resetToday() }
        changed()
    }

    /// On a new phone, brings back what an earlier one saved.
    private func restore(_ github: GitHubLog, _ connection: GitHubLog.Connection) async throws {
        var files: [(path: String, data: Data, workout: WorkoutFile)] = []
        for path in try await github.list(GitHubLog.workoutsPath, connection) where path.hasSuffix(".json") {
            guard let data = try await github.read(path, connection) else { continue }
            if let workout = try? JSONDecoder().decode(WorkoutFile.self, from: data) { files.append((path, data, workout)) }
        }
        let changes = try await github.read(GitHubLog.changesPath, connection)
        let base = try await github.read(GitHubLog.basePath, connection)
        guard log.workouts.isEmpty, session == nil else { return }
        for file in files { save(file.workout) }
        if let base, let old = try? JSONDecoder().decode(Checkpoint.self, from: base),
           trySaving({ try store.save(old, as: "rules-start") }) {
            log.base = old
            digests[GitHubLog.basePath] = Self.digest(old)
        }
        if let changes, let old = try? JSONDecoder().decode([Change].self, from: changes) {
            let all = old + log.changes.filter { change in !old.contains { $0.id == change.id } }
            guard trySaving({ try store.save(all, as: "changes") }) else { return }
            log = TrainingLog(settings: log.settings, workouts: log.workouts, changes: all, base: log.base)
            digests[GitHubLog.changesPath] = Self.digest(all)
        }
        remember { memory in
            for file in files { memory.uploaded[file.path] = Self.digest(file.data) }
            if let base { memory.uploaded[GitHubLog.basePath] = Self.digest(base) }
            if let changes { memory.uploaded[GitHubLog.changesPath] = Self.digest(changes) }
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
            // Again until nothing is waiting, because something may change meanwhile.
            while let next = nextUpload() {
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
        if isWaiting(GitHubLog.changesPath), !log.changes.isEmpty, let data = try? WorkoutFile.encoder.encode(log.changes) {
            return (GitHubLog.changesPath, data, "Weights and reports")
        }
        if isWaiting(GitHubLog.basePath), let base = log.base, let data = try? WorkoutFile.encoder.encode(base) {
            return (GitHubLog.basePath, data, "Start of new rules")
        }
        return nil
    }
}
