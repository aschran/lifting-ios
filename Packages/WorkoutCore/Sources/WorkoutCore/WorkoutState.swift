import Foundation

/// A workout as it stands, worked out from its events. The phone, the Watch and the pop-up all show this.
///
/// It never depends on the time of day: screens that change by themselves compare its dates with now.
public struct WorkoutState: Equatable, Sendable {
    public struct SetState: Equatable, Sendable {
        public enum Outcome: Equatable, Sendable {
            case done(Performance)
            case skipped(SkipReason)
        }

        public var outcome: Outcome
        public var note = ""
        /// Skipped by ending the workout early.
        public var byEnding = false

        public var performance: Performance? { if case .done(let done) = outcome { done } else { nil } }
        public var skipReason: SkipReason? { if case .skipped(let why) = outcome { why } else { nil } }
    }

    public struct PainReport: Equatable, Sendable {
        public var exercise: Exercise
        public var place: Pain.Place
        public var response: PainResponse
        public var weight: Double?
        /// The number of the set that hurt, if there was one.
        public var set: Int?
        public var at: Date
    }

    /// One line of the program today.
    public struct Line: Equatable, Sendable, Identifiable {
        public let slot: Slot
        public internal(set) var plan: SlotPlan
        /// What to do now: the planned exercise, or its replacement after a switch.
        public internal(set) var now: Prescription
        public internal(set) var switched = false
        /// Chosen by hand for the remaining sets.
        public internal(set) var handWeight: Double?
        /// Sets done when the weight was last chosen by hand, so a later suggestion can replace it.
        var doneAtHandWeight = 0
        public internal(set) var sets: [Int: SetState] = [:]
        public internal(set) var warmedUp = false
        public internal(set) var pains: [PainReport] = []
        public internal(set) var stopped = false

        init?(_ plan: SlotPlan) {
            guard let now = plan.prescription else { return nil }
            slot = plan.slot
            self.plan = plan
            self.now = now
            normalSets = now.sets
            bonusSets = now.bonusSets
        }

        public var id: Slot { slot }
        public let normalSets: Int
        public let bonusSets: Int
        public var exercise: Exercise { now.exercise }

        public var doneSets: [(number: Int, set: Performance)] {
            sets.sorted { $0.key < $1.key }.compactMap { number, set in set.performance.map { (number, $0) } }
        }
        public var isStarted: Bool { !doneSets.isEmpty }
        public func isResolved(_ number: Int) -> Bool { sets[number] != nil }
        public var unresolved: [Int] { (1...normalSets).filter { !isResolved($0) } }
        public var isDone: Bool { unresolved.isEmpty }
        /// Skipped sets are left out.
        public var setsPlanned: Int { (1...normalSets).filter { sets[$0]?.skipReason == nil }.count }

        public var isFinding: Bool { now.weight == nil }

        /// For the next set.
        public var weight: Double {
            guard isFinding else { return handWeight ?? now.weight! }
            let done = doneSets.map(\.set).filter { $0.exercise == exercise }
            if let handWeight, doneAtHandWeight == done.count { return handWeight }
            let old: Double? = if case .find(let old) = now.target { old } else { nil }
            return Finding.suggestion(for: exercise, old: old, after: done, target: now, hurtAt: limit).weight
        }

        /// The lightest weight of the present exercise that hurt today.
        var hurtAt: Double? { pains.filter { $0.exercise == exercise }.compactMap(\.weight).min() }

        /// Suggestions while finding a weight stay below this: what hurt today or last time.
        var limit: Double? { [hurtAt, now.lastHurt].compactMap { $0 }.min() }

        /// Reps to start from when logging: the top of the range, then whatever was logged last.
        public var usualReps: Int {
            doneSets.last { $0.set.exercise == exercise }?.set.reps ?? now.reps.upperBound
        }

        public var warmUps: [Program.WarmUp] {
            if isFinding {
                // The first try is light, so nothing as heavy as that. An empty bar needs no warm-up.
                return Program.warmUps(for: exercise, at: weight).filter { exercise.isBodyweight || $0.weight < weight }
            }
            return handWeight.map { Program.warmUps(for: exercise, at: $0) } ?? now.warmUps
        }
    }

    public struct Running: Equatable, Sendable {
        public var ref: SetRef
        /// `nil` for a set that wasn't started with Start.
        public var start: Date?
    }

    public struct Rest: Equatable, Sendable {
        public var start: Date
        public var end: Date
        /// Before an optional set: no buzz.
        public var isQuiet: Bool
        /// Start is greyed out until then.
        public var lockedUntil: Date

        /// Never longer than intended, even if the other device's clock is wrong.
        public func isLocked(at now: Date) -> Bool {
            now < lockedUntil && lockedUntil.timeIntervalSince(now) <= WorkoutState.lockTime
        }
    }

    public enum Phase: Equatable, Sendable {
        case warmUp([Program.WarmUp])
        /// The first set of an exercise, with no timer.
        case ready
        case running(Running)
        /// Also after time is up.
        case rest(Rest)
        /// Every main set is logged or skipped.
        case ended
    }

    public struct Current: Equatable, Sendable {
        public var station: Station
        public var ref: SetRef
    }

    /// The exercise that was just finished.
    public struct Completion: Equatable, Sendable {
        public var station: Station
        public var last: SetRef
        public var at: Date
    }

    public struct NextWeightAnswer: Equatable, Sendable {
        public var exercise: Exercise
        public var above: Double
        public var guess: Double
        /// `nil` for "Not sure".
        public var real: Double?
        public var at: Date
    }

    public let id: UUID
    public let beginning: Beginning
    public internal(set) var lines: [Line]
    public internal(set) var order: [Station]
    var previousOrder: [Station]?
    public internal(set) var pick: Slot?
    public internal(set) var running: Running?
    private struct BeforeRun: Equatable, Sendable {
        var pick: Slot?
        var warmed: [Slot]
        var bonusStarted: Set<Station>
        var currentSince: Date
        var cameByLogging: Bool
    }
    private var beforeRun: BeforeRun?
    var bonusStarted: Set<Station> = []
    public internal(set) var bonusDeclined = false
    public internal(set) var lastLogged: SetRef?
    /// The last set that was logged or skipped.
    public internal(set) var lastResolved: SetRef?
    public internal(set) var completion: Completion?
    public internal(set) var endedEarly: SkipReason?
    public internal(set) var nextWeights: [NextWeightAnswer] = []
    public internal(set) var painAnswers: [Settings.Key: Pain.PainFree] = [:]
    public internal(set) var weightAnswers: [Settings.Key: WeightAnswer] = [:]
    public internal(set) var skipFourthSets: Bool?
    public internal(set) var finished: Date?
    public internal(set) var finishedByItself = false
    private var wasDeleted = false
    /// Deleted by choice, or forgotten with nothing in it. A set that turns up later from the other device
    /// brings a forgotten workout back.
    public var isDeleted: Bool { wasDeleted || finishedByItself && isEmpty }
    /// The last time anything was done.
    private var lastActivity: Date
    public internal(set) var isRecordedByWatch = false

    /// When the current set became current, and whether that was by logging or skipping the one before.
    private var currentSince: Date
    private var cameByLogging = false

    // MARK: - From events

    /// - Parameter events: of one workout, in any order.
    public init?(_ events: [Event]) {
        var seen: Set<UUID> = []
        let sorted = events.filter { seen.insert($0.id).inserted }.sorted(by: Event.isBefore)
        guard let first = sorted.first(where: { if case .began = $0.action { true } else { false } }),
              case .began(let beginning) = first.action else { return nil }
        id = first.workout
        self.beginning = beginning
        lines = beginning.plan.slots.compactMap(Line.init)
        order = beginning.order
        currentSince = beginning.time
        lastActivity = beginning.time
        // A poor order chosen before the start can still be put back.
        if hasPoorOrder { previousOrder = Station.usualOrder(for: beginning.plan) }
        for event in sorted where event.workout == id && event.id != first.id { apply(event) }
    }

    private mutating func apply(_ event: Event) {
        let before = current
        let wasDone = Set(order.filter(isDone))
        var isLogging = false
        var isManual = false

        switch event.action {
        case .began: return
        case .warmedUp(let slot):
            self[slot]?.warmedUp = true
        case .started(let ref, let at):
            begin(Running(ref: ref, start: at))
        case .enteredWithoutStart(let ref):
            begin(Running(ref: ref, start: nil))
        case .undidStart:
            guard running != nil else { return }
            running = nil
            if let beforeRun {
                // The rest that was counting goes on.
                pick = beforeRun.pick
                currentSince = beforeRun.currentSince
                cameByLogging = beforeRun.cameByLogging
                bonusStarted = beforeRun.bonusStarted
                for line in lines.indices {
                    lines[line].warmedUp = beforeRun.warmed.contains(lines[line].slot) || lines[line].isStarted
                }
            }
            beforeRun = nil
            // That set was the only reason not to switch yet.
            spareTheBack()
            return
        case .reassigned(let ref):
            guard running != nil, self[ref.slot]?.isResolved(ref.number) == false else { return }
            running!.ref = ref
            pick = planned?.ref.slot == ref.slot ? nil : ref.slot
            self[ref.slot]?.warmedUp = true
        case .logged(let ref, let set):
            guard isReal(ref) else { return }
            reopenIfForgotten()
            self[ref.slot]!.sets[ref.number] = SetState(
                outcome: .done(set), note: self[ref.slot]!.sets[ref.number]?.note ?? "")
            self[ref.slot]!.warmedUp = true
            if ref.number > self[ref.slot]!.normalSets { bonusStarted.insert(Station([ref.slot], isBonusSet: true)) }
            // A late event from the other device must not move the rest clock back.
            if lastLogged.flatMap(end(of:)).map({ $0 <= set.end }) ?? true { lastLogged = ref }
            lastResolved = ref
            running = nil
            beforeRun = nil
            pick = nil
            isLogging = true
        case .corrected(let ref, let weight, let reps, let repsLeft):
            guard var set = self[ref.slot]?.sets[ref.number]?.performance else { return }
            // The weight that hurt was a slip too.
            for index in self[ref.slot]!.pains.indices
            where self[ref.slot]!.pains[index].exercise == set.exercise && self[ref.slot]!.pains[index].set == ref.number {
                self[ref.slot]!.pains[index].weight = weight
            }
            set.weight = weight
            set.reps = reps
            set.repsLeft = repsLeft
            self[ref.slot]!.sets[ref.number]!.outcome = .done(set)
        case .noted(let ref, let note):
            self[ref.slot]?.sets[ref.number]?.note = note
        case .skipped(let refs, let why):
            skip(refs, why)
            isLogging = true
        case .unskipped(let refs):
            for ref in refs {
                guard let why = self[ref.slot]?.sets[ref.number]?.skipReason else { continue }
                self[ref.slot]!.sets[ref.number] = nil
                // Going on after all takes back "stop for today", but not for a set skipped for another reason.
                // It still hurt, so the report stays.
                if self[ref.slot]!.stopped && why == .itHurts {
                    self[ref.slot]!.stopped = false
                    let normal = self[ref.slot]!.normalSets
                    self[ref.slot]!.sets = self[ref.slot]!.sets.filter { $0.key <= normal || $0.value.skipReason != .itHurts }
                }
            }
            if running == nil { pick = nil }
            completion = nil
            isManual = true
        case .changedWeight(let slot, let weight):
            guard let line = self[slot] else { return }
            self[slot]!.handWeight = weight
            self[slot]!.doneAtHandWeight = line.doneSets.count { $0.set.exercise == line.exercise }
        case .replaced(let slot):
            replace(slot)
            isManual = true
        case .hurt(let slot, let exercise, let place, let response, let weight, let number):
            let last = running?.ref.slot == slot ? running?.ref.number
                : self[slot]?.doneSets.last { $0.set.exercise == exercise && $0.set.weight == weight }?.number
            hurt(slot, PainReport(exercise: exercise, place: place, response: response, weight: weight, set: number ?? last, at: event.at))
        case .ordered(let new):
            guard Set(new) == Set(order) else { return }
            if previousOrder == nil || !hasPoorOrder { previousOrder = order }
            order = new
            // Moving on to another exercise also ends "one set, then back".
            if running == nil { pick = nil }
            isManual = true
        case .putOrderBack:
            guard let previousOrder else { return }
            order = previousOrder
            self.previousOrder = nil
            pick = nil
            isManual = true
        case .picked(let slot):
            pick = slot.flatMap { slot in planned?.ref.slot == slot ? nil : slot }
            isManual = true
        case .startedBonus(let station):
            bonusStarted.insert(station)
        case .declinedBonus:
            bonusDeclined = true
        case .endedEarly(let why):
            endedEarly = why
            running = nil
            pick = nil
            for station in order where !station.isBonus || station == before?.station {
                for slot in station.slots {
                    for number in numbers(of: slot, in: station) where self[slot]!.sets[number] == nil {
                        self[slot]!.sets[number] = SetState(outcome: .skipped(why), byEnding: true)
                    }
                }
            }
            completion = nil
            isManual = true
        case .undidEnd:
            endedEarly = nil
            for line in lines.indices { lines[line].sets = lines[line].sets.filter { !$0.value.byEnding } }
            isManual = true
        case .answeredNextWeight(let exercise, let above, let guess, let real):
            nextWeights.removeAll { $0.exercise == exercise && $0.above == above }
            nextWeights.append(.init(exercise: exercise, above: above, guess: guess, real: real, at: event.at))
        case .answeredPain(let slot, let exercise, let answer): painAnswers[.init(slot, exercise)] = answer
        case .answeredWeight(let slot, let exercise, let answer): weightAnswers[.init(slot, exercise)] = answer
        case .answeredFourthSets(let skip): skipFourthSets = skip
        case .replanned(let plan):
            replan(plan)
        case .finished(let at, let byItself):
            if byItself {
                // Decided by a device that didn't know the workout was still going, or already finished.
                guard finished == nil, event.at >= lastActivity + patience - 1 else { return }
                finished = lastEnd ?? at
            } else {
                finished = max(at, lastEnd ?? at)
            }
            finishedByItself = byItself
            return
        case .deleted: wasDeleted = true
        case .recordingInHealth: isRecordedByWatch = true
        }

        spareTheBack()
        if event.action != .recordingInHealth { lastActivity = max(lastActivity, event.at) }
        if let running, self[running.ref.slot]?.isResolved(running.ref.number) ?? true { self.running = nil }
        if let pick, self[pick]?.isDone ?? true { self.pick = nil }
        if let ref = lastResolved, isLogging, let station = order.first(where: {
            $0.slots.contains(ref.slot) && isDone($0) && !wasDone.contains($0)
        }) {
            completion = Completion(station: station, last: ref, at: event.at)
        }
        if current != before {
            currentSince = event.at
            cameByLogging = isLogging && !isManual
        }
    }

    private mutating func begin(_ running: Running) {
        guard isReal(running.ref) else { return }
        beforeRun = BeforeRun(pick: pick, warmed: lines.filter(\.warmedUp).map(\.slot), bonusStarted: bonusStarted,
                              currentSince: currentSince, cameByLogging: cameByLogging)
        reopenIfForgotten()
        self.running = running
        self[running.ref.slot]!.warmedUp = true
        if running.ref.number > self[running.ref.slot]!.normalSets {
            bonusStarted.insert(Station([running.ref.slot], isBonusSet: true))
        }
        if planned?.ref.slot != running.ref.slot { pick = running.ref.slot }
    }

    /// Whether an exercise's plan can still change today.
    public func isUntouched(_ slot: Slot, _ exercise: Exercise) -> Bool {
        guard let line = self[slot] else { return false }
        return !line.doneSets.contains { $0.set.exercise == exercise }
            && !(running?.ref.slot == slot && line.exercise == exercise)
    }

    /// The planned exercise and its replacement change separately, each only if it hasn't been done.
    private mutating func replan(_ plan: SlotPlan) {
        guard var line = self[plan.slot] else { return }
        func updated(_ old: Prescription?) -> Prescription? {
            guard let old, isUntouched(plan.slot, old.exercise), let new = plan.prescription(for: old.exercise),
                  new.sets == old.sets else { return old }
            return new
        }
        let before = line.now
        line.plan = SlotPlan(slot: plan.slot, prescription: updated(line.plan.prescription),
                             replacement: updated(line.plan.replacement), change: line.plan.change, returns: line.plan.returns)
        if let now = line.plan.prescription(for: line.exercise), now != before {
            line.now = now
            line.handWeight = nil
        }
        self[plan.slot] = line
    }

    /// One device ended a workout it thought was forgotten, while the other was still in use.
    private mutating func reopenIfForgotten() {
        if finishedByItself {
            finished = nil
            finishedByItself = false
        }
    }

    private mutating func skip(_ refs: [SetRef], _ why: SkipReason) {
        // Never over a logged set, whichever came first.
        for ref in refs where isReal(ref) && self[ref.slot]!.sets[ref.number] == nil {
            self[ref.slot]!.sets[ref.number] = SetState(outcome: .skipped(why))
            lastResolved = ref
            if running?.ref == ref { running = nil }
        }
        if let pick, refs.contains(where: { $0.slot == pick }) { self.pick = nil }
    }

    private mutating func replace(_ slot: Slot) {
        guard let line = self[slot], !line.switched, let replacement = line.plan.replacement else { return }
        self[slot]!.now = replacement
        self[slot]!.switched = true
        self[slot]!.handWeight = nil
        self[slot]!.warmedUp = false
        if running?.ref.slot == slot { running = nil }
    }

    private mutating func hurt(_ slot: Slot, _ report: PainReport) {
        guard let line = self[slot] else { return }
        self[slot]!.pains.append(report)
        switch report.response {
        case .switched where line.exercise == report.exercise: replace(slot)
        case .stopped:
            self[slot]!.stopped = true
            // Bonus sets of the same exercise too.
            skip((1...(line.normalSets + line.bonusSets)).map { SetRef(slot, $0) }, .itHurts)
        case .afterwards where line.exercise == report.exercise && line.isDone:
            // No bonus sets of something that hurt. Not by `skip`, because this isn't the latest set.
            for number in 1...(line.normalSets + line.bonusSets)
            where line.sets[number] == nil && running?.ref != SetRef(slot, number) {
                self[slot]!.sets[number] = SetState(outcome: .skipped(.itHurts))
            }
        default: break
        }
    }

    /// Once the lower back hurts, squats and hip extensions still to come today give way to their replacements.
    /// A set in progress never changes its exercise, but the ones after it do. So do skipped sets that are done
    /// after all.
    private mutating func spareTheBack() {
        guard lines.contains(where: { $0.pains.contains { $0.place == .lowerBack } }) else { return }
        for line in lines where !line.isDone && running?.ref.slot != line.slot
            && (line.exercise == .squat || line.exercise == .hipExtension) {
            if line.plan.replacement != nil {
                replace(line.slot)
            } else {
                for number in line.unresolved { self[line.slot]!.sets[number] = SetState(outcome: .skipped(.itHurts)) }
            }
        }
    }

    // MARK: - Looking things up

    public subscript(slot: Slot) -> Line? {
        get { lines.first { $0.slot == slot } }
        set {
            guard let index = lines.firstIndex(where: { $0.slot == slot }), let newValue else { return }
            lines[index] = newValue
        }
    }

    /// The weight that hurts, when that is reported now. Between sets, the next set may already be planned
    /// heavier than the one that hurt.
    public func weightThatHurts(_ slot: Slot) -> Double {
        guard let line = self[slot] else { return 0 }
        let last = line.doneSets.last { $0.set.exercise == line.exercise }?.set.weight
        return running?.ref.slot == slot ? line.weight : min(line.weight, last ?? line.weight)
    }

    /// Whether something can still be done about pain in a finished set today, such as going lighter.
    public func canStillChange(_ ref: SetRef) -> Bool {
        guard let line = self[ref.slot] else { return false }
        return !line.isDone && line.exercise == set(ref)?.performance?.exercise
    }

    public func set(_ ref: SetRef) -> SetState? { self[ref.slot]?.sets[ref.number] }
    private func end(of ref: SetRef) -> Date? { set(ref)?.performance?.end }
    public var lastEnd: Date? { lines.flatMap { $0.doneSets.map(\.set.end) }.max() }
    public var doneCount: Int { lines.reduce(0) { $0 + $1.doneSets.count } }
    public var hasPain: Bool { lines.contains { !$0.pains.isEmpty } }
    /// Nothing worth saving.
    public var isEmpty: Bool { doneCount == 0 && !hasPain }

    private func isReal(_ ref: SetRef) -> Bool {
        self[ref.slot].map { (1...($0.normalSets + $0.bonusSets)).contains(ref.number) } ?? false
    }

    public func numbers(of slot: Slot, in station: Station) -> [Int] {
        guard let line = self[slot] else { return [] }
        return station.isBonusSet
            ? Array((line.normalSets + 1)..<(line.normalSets + line.bonusSets + 1)) : Array(1...line.normalSets)
    }

    public func isDone(_ station: Station) -> Bool {
        station.slots.allSatisfy { slot in numbers(of: slot, in: station).allSatisfy { self[slot]!.isResolved($0) } }
    }

    private func firstUnresolved(_ slot: Slot, in station: Station) -> Int? {
        numbers(of: slot, in: station).first { !self[slot]!.isResolved($0) }
    }

    /// The set that is next in the planned order.
    public var planned: Current? {
        for (index, station) in order.enumerated() where !isDone(station) {
            let mainSetsFollow = order[(index + 1)...].contains { !$0.isBonus && !isDone($0) }
            guard !station.isBonus || bonusStarted.contains(station) || mainSetsFollow else { continue }
            // In a pair, the one that is behind goes next.
            let next = station.slots.compactMap { slot in firstUnresolved(slot, in: station).map { SetRef(slot, $0) } }
                .enumerated().min { ($0.element.number, $0.offset) < ($1.element.number, $1.offset) }
            return next.map { Current(station: station, ref: $0.element) }
        }
        return nil
    }

    /// The set to do now.
    public var current: Current? {
        if let running, let station = station(of: running.ref) { return Current(station: station, ref: running.ref) }
        if let pick, let number = self[pick]?.unresolved.first, let station = station(of: SetRef(pick, number)) {
            return Current(station: station, ref: SetRef(pick, number))
        }
        return planned
    }

    public func station(of ref: SetRef) -> Station? {
        order.first { $0.slots.contains(ref.slot) && numbers(of: ref.slot, in: $0).contains(ref.number) }
    }

    /// Bonus sets on offer once the main sets are done.
    public var bonusOffer: Station? {
        guard phase == .ended, !bonusDeclined, endedEarly == nil else { return nil }
        return order.first { $0.isBonus && !isDone($0) }
    }

    // MARK: - Phase and rest

    public var phase: Phase {
        guard let current, let line = self[current.ref.slot] else { return .ended }
        if let running { return .running(running) }
        let warmUps = warmUps(for: line)
        if !line.warmedUp && !warmUps.isEmpty { return .warmUp(warmUps) }
        if let rest = rest(before: current), rest.end > currentSince { return .rest(rest) }
        return .ready
    }

    private func warmUps(for line: Line) -> [Program.WarmUp] {
        if line.isStarted { return [] }
        let isFirst = !lines.contains { $0.slot != line.slot && $0.isStarted }
        return line.warmUps.filter { !$0.onlyIfFirst || isFirst }
    }

    static let shortestReturn: TimeInterval = 60
    static let lockTime: TimeInterval = 15

    private func restSeconds(after slot: Slot, in station: Station) -> TimeInterval {
        guard Program.alternating.contains(slot) else { return TimeInterval(self[slot]?.now.rest ?? 0) }
        let curls = self[.curl].map { !$0.isDone } ?? false
        return TimeInterval(curls ? Program.rules(for: slot).rest : Program.tricepsRestAlone)
    }

    /// The rest before a set: what is left of the exercise's own rest, or a minute after another
    /// exercise's set, whichever is longer. None before an exercise's first set.
    private func rest(before next: Current) -> Rest? {
        guard let last = lastLogged, let lastEnd = end(of: last) else { return nil }
        let slot = next.ref.slot
        var starts: [(start: Date, end: Date)] = []
        if next.station.isPair && next.station.slots.contains(last.slot) {
            starts = [(lastEnd, lastEnd + restSeconds(after: last.slot, in: next.station))]
        } else if let own = self[slot]?.doneSets.map(\.set.end).max() {
            starts = [(own, own + restSeconds(after: slot, in: next.station))]
            if last.slot != slot { starts.append((lastEnd, lastEnd + Self.shortestReturn)) }
        }
        guard let longest = starts.max(by: { $0.end < $1.end }) else { return nil }
        let isQuiet = next.station.isBonusSet
        return Rest(start: longest.start, end: longest.end, isQuiet: isQuiet,
                    lockedUntil: cameByLogging && !isQuiet ? lastEnd + Self.lockTime : .distantPast)
    }

    /// The quiet rest shown with the offer of a bonus set.
    public var bonusRest: Rest? {
        bonusOffer.flatMap { station in
            firstUnresolved(station.slots[0], in: station).flatMap {
                rest(before: Current(station: station, ref: SetRef(station.slots[0], $0)))
            }
        }
    }

    /// Whether Start and "Already did it" work.
    public func canStart(at now: Date) -> Bool {
        switch phase {
        case .warmUp, .ready: true
        case .rest(let rest): !rest.isLocked(at: now)
        case .running, .ended: false
        }
    }

    // MARK: - Ending by itself

    static let forgottenFinish: TimeInterval = 30 * 60
    static let abandoned: TimeInterval = 2 * 60 * 60

    public var mainSetsAreDone: Bool { order.allSatisfy { $0.isBonus || isDone($0) } }

    private var patience: TimeInterval { mainSetsAreDone ? Self.forgottenFinish : Self.abandoned }

    /// When the workout ends if nothing more happens. If it is still empty then, there is nothing to save.
    public var endsByItself: Date? {
        finished == nil && !isDeleted ? max(lastActivity, lastEnd ?? lastActivity) + patience : nil
    }

    /// When a finished workout ended.
    public var ended: Date? { finished.map { max($0, lastEnd ?? $0) } }
}
