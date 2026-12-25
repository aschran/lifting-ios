import SwiftUI
import WatchKit
import WorkoutCore

/// Shows one thing at a time, and never the next exercise while one is unfinished.
struct WatchRoot: View {
    @Environment(WatchHost.self) private var host

    var body: some View {
        @Bindable var model = host.model
        // Once a second is enough for the clocks, the ring and the changes at 15 seconds and at zero.
        TimelineView(.periodic(from: anchor, by: 1)) { context in
            // watchOS may draw a moment ahead of time. Made-up workouts have a clock of their own.
            let now = host.isDemo ? host.model.now() : max(context.date, host.model.now())
            Canvas208(now: now) { screen(now: now) }
        }
        .alert("Not saved", isPresented: $model.saveError) { Button("OK") {} } message: { Text("The Watch is full. Log this set on your phone.") }
    }

    private var anchor: Date {
        guard let state = host.model.session?.state else { return .distantPast }
        let date = switch state.phase {
        case .rest(let rest): rest.end
        case .running(let running): running.start ?? state.beginning.time
        default: state.lastEnd ?? state.beginning.time
        }
        return date.addingTimeInterval(-3600)
    }

    @ViewBuilder private func screen(now: Date) -> some View {
        if let session = host.model.session {
            let state = session.state
            if let fix = host.fix {
                FixScreen(fix: fix)
            } else if case .running(let running) = state.phase {
                LiftingScreen(state: state, running: running, now: now)
            } else if let reply = host.reply {
                ReplyScreen(text: reply)
            } else if let done = justDone(state, now) {
                DoneScreen(state: state, completion: done)
            } else if !isRestOver(state, now), let question = host.model.verdict.machineQuestion {
                MachineScreen(question: question)
            } else {
                switch state.phase {
                case .warmUp(let sets): WarmUpScreen(state: state, sets: sets)
                case .ready: ReadyScreen(state: state)
                case .rest(let rest): RestScreen(state: state, rest: rest, now: now)
                case .running: EmptyView()
                case .ended: EndScreen(session: session, now: now)
                }
            }
        } else if host.model.justFinished {
            Words("Finished ✓", 22, Paint.finished, .bold).at(110)
            Words("Next weights are", 16, Paint.second).at(140)
            Words("on your phone", 16, Paint.second).at(160)
        } else {
            Words("Start on", 20, .white, .bold).at(108)
            Words("your phone", 20, .white, .bold).at(134)
            if let next = host.model.nextWorkout { Words("\(next) is next", 15, Paint.second).at(166) }
        }
    }

    /// A question still open when a rest ends gives way to the next set.
    private func isRestOver(_ state: WorkoutState, _ now: Date) -> Bool {
        if case .rest(let rest) = state.phase { rest.end <= now } else { false }
    }

    /// For 15 seconds after an exercise's last set, unless Next was tapped.
    private func justDone(_ state: WorkoutState, _ now: Date) -> WorkoutState.Completion? {
        guard let done = state.completion, done.last != host.dismissed, state.set(done.last)?.performance != nil,
              now.timeIntervalSince(done.at) < WatchModel.doneTime, state.lastResolved == done.last else { return nil }
        return done
    }
}

private func line(_ state: WorkoutState) -> (WorkoutState.Line, SetRef)? {
    state.current.flatMap { current in state[current.ref.slot].map { ($0, current.ref) } }
}

private func setName(_ line: WorkoutState.Line, _ ref: SetRef) -> String {
    ref.number > line.normalSets ? "Bonus" : "Set \(ref.number)"
}

private struct WarmUpScreen: View {
    @Environment(WatchHost.self) private var host
    let state: WorkoutState
    let sets: [Program.WarmUp]

    var body: some View {
        if let (line, ref) = line(state) {
            HeartRate()
            Words("\(line.exercise.shortTitle) warm-up", 16, Paint.second).at(60)
            ForEach(Array(sets.enumerated()), id: \.offset) { index, set in
                Words(set.weight == 0 ? "\(set.reps) easy reps" : "\(Exercise.number(set.weight)) × \(set.reps)", sets.count == 1 ? 28 : 31, .white, .bold)
                    .at(sets.count == 1 ? 120 : 94 + CGFloat(index) * 36)
            }
            WatchButton(title: "Warm-up done", place: .lower, isGo: true) { host.move { host.model.perform(.warmedUp(ref.slot)) } }
        }
    }
}

private struct StartButton: View {
    @Environment(WatchHost.self) private var host
    let title: String
    var isGo = false
    var isOff = false

    var body: some View {
        WatchButton(title: title, place: .lower, isGo: isGo, isOff: isOff) { host.move { host.model.startSet(timed: true) } }
    }
}

private struct AlreadyDidButton: View {
    @Environment(WatchHost.self) private var host
    var body: some View { WatchButton(title: "Already did it", place: .upper) { host.move { host.model.startSet(timed: false) } } }
}

private struct ReadyScreen: View {
    let state: WorkoutState

    var body: some View {
        if let (line, ref) = line(state) {
            HeartRate()
            Words("\(line.exercise.shortTitle) · \(setName(line, ref))", 18, Paint.second).at(62)
            Words(line.exercise.label(line.weight), 36, .white, .bold).at(98)
            Words("◎ \(line.now.targetLabel)", 20, Paint.target, .bold).at(127).accessibilityLabel(line.now.spokenTarget)
            AlreadyDidButton()
            StartButton(title: "Start set", isGo: true)
        }
    }
}

private struct LiftingScreen: View {
    @Environment(WatchHost.self) private var host
    let state: WorkoutState
    let running: WorkoutState.Running
    let now: Date

    var body: some View {
        @Bindable var model = host.model
        if let (line, _) = line(state) {
            Corner(text: "\(line.exercise.shortTitle) \(line.exercise.shortLabel(line.weight))")
            if let start = running.start {
                Words(watchMinutes(max(0, Int(now.timeIntervalSince(start)))), 16, Paint.second).at(left: 18, 74, width: 50)
            }
            RepsDial(reps: $model.draftReps, target: "◎ target \(line.now.reps.upperBound)")
            RepsLeftGrid(target: line.now.repsLeft) { left in host.move { host.model.log(repsLeft: left) } }
            SmallButton(name: "Undo start") { host.move { host.model.perform(.undidStart) } } label: {
                VStack(spacing: 1) {
                    UndoIcon().stroke(style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round)).frame(width: 19, height: 19)
                    Text("Undo").font(.system(size: 13, weight: .semibold))
                }
            }
        }
    }
}

/// The number the crown changes.
private struct RepsDial: View {
    @Binding var reps: Int
    var target: String?
    /// Where the crown is between two numbers, so that a slow turn adds up.
    @State private var crown = 0.0
    @FocusState private var hasCrown: Bool

    var body: some View {
        let isWide = reps > 9
        Words("RIR", 15, Paint.second).at(left: 20, 98, width: 36)
        Words("\(reps)", isWide ? 52 : 62, .white, .bold).at(isWide ? 92 : 95, x: 86, width: 66)
            .focusable()
            .focused($hasCrown)
            .digitalCrownRotation(
                $crown, from: 0, through: 60, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) {
                let turned = max(0, Int(crown.rounded()))
                if turned != reps { reps = turned }
            }
            .onChange(of: reps, initial: true) { if Int(crown.rounded()) != reps { crown = Double(reps) } }
            .onAppear { hasCrown = true }
            .accessibilityLabel("\(reps) reps")
            .accessibilityAdjustableAction { reps = max(0, reps + ($0 == .increment ? 1 : -1)) }
        Words("reps", 17).at(left: isWide ? 120 : 108, 78, width: 60).accessibilityHidden(true)
        if let target { Words(target, 14, Paint.target).at(left: isWide ? 120 : 108, 97, width: 84) }
    }
}

private struct RestScreen: View {
    @Environment(WatchHost.self) private var host
    let state: WorkoutState
    let rest: WorkoutState.Rest
    let now: Date

    var body: some View {
        if let (line, ref) = line(state) {
            let left = rest.end.timeIntervalSince(now), whole = rest.end.timeIntervalSince(rest.start)
            let last = state.lastResolved.flatMap(state.set)?.performance
            HeartRate()
            if left <= 0 {
                Ring(full: 1, color: Paint.go)
                clock(42, Paint.go).at(78)
                Words("\(line.exercise.shortTitle) \(line.exercise.shortLabel(line.weight)) · \(setName(line, ref))", 17).at(101, width: 176)
                target(line).at(127, width: 172)
                AlreadyDidButton()
                StartButton(title: "Start set", isGo: true)
            } else {
                Ring(full: min(1, left / max(1, whole)), color: Paint.rest)
                if rest.isLocked(at: now) {
                    clock(54, .white).at(92)
                    Words(last.map { "✓ \($0.label)" } ?? "Skipped", 17, Paint.second, .medium).at(121)
                    if last != nil { WatchButton(title: "Fix last set", place: .upper) { host.move { host.openFix() } } }
                    StartButton(title: "Start early", isOff: true)
                } else {
                    clock(50, .white).at(88)
                    Words(isSwitch(ref) ? "Switch to \(line.exercise.shortTitle.lowercased())" : "\(line.exercise.shortTitle) · \(setName(line, ref))", 16, Paint.second).at(114)
                    Words(line.exercise.label(line.weight), 26, .white, .bold).at(142)
                    target(line).at(171, width: 172)
                    StartButton(title: "Start early")
                }
            }
        }
    }

    private func isSwitch(_ ref: SetRef) -> Bool { state.lastLogged.map { $0.slot != ref.slot } ?? false }

    private func clock(_ size: CGFloat, _ color: Color) -> Words { Words(watchClock(until: rest.end, now: now), size, color, .bold) }

    private func target(_ line: WorkoutState.Line) -> some View {
        Words("◎ \(line.now.targetLabel)", line.now.reps.upperBound > 9 ? 19 : 21, Paint.target, .bold)
            .accessibilityLabel(line.now.spokenTarget)
    }
}

private struct DoneScreen: View {
    @Environment(WatchHost.self) private var host
    let state: WorkoutState
    let completion: WorkoutState.Completion

    var body: some View {
        HeartRate()
        Words(title, title.count > 14 ? 22 : 27, .white, .bold).at(86)
        if let done = state.set(completion.last)?.performance { Words("✓ \(done.label)", 17, Paint.second, .medium).at(119) }
        WatchButton(title: "Fix last set", place: .upper) { host.move { host.openFix() } }
        WatchButton(title: "Next ›", place: .lower, isGo: true) { host.move { host.next(completion.last) } }
    }

    private var title: String {
        if completion.station.isBonusSet { return "Bonus set done" }
        if state.phase == .ended && !completion.station.isBonus { return "Last set done" }
        if completion.station.isPair { return "Both done" }
        return "\(state[completion.last.slot]?.exercise.shortTitle ?? "") done"
    }
}

private struct FixScreen: View {
    @Environment(WatchHost.self) private var host
    let fix: WatchHost.Fix

    var body: some View {
        Corner(text: "Fix last set")
        RepsDial(reps: Binding(get: { host.fix?.reps ?? 0 }, set: { host.fix?.reps = $0 }))
        RepsLeftGrid(target: fix.repsLeft, isTarget: false) { left in host.move { host.saveFix(repsLeft: left) } }
        SmallButton(name: "Cancel") { host.fix = nil } label: { Image(systemName: "xmark").font(.system(size: 20, weight: .semibold)) }
    }
}

private struct MachineScreen: View {
    @Environment(WatchHost.self) private var host
    let question: MachineQuestion
    /// Steps of 5 above the first guess.
    @State private var crown = 0.0
    @FocusState private var hasCrown: Bool

    var body: some View {
        let weight = host.nextWeight ?? question.guess
        HeartRate()
        Words("Next weight after \(Exercise.number(question.above))?", 16).at(66)
        Words(Exercise.number(weight), 52, .white, .bold).at(118)
            .focusable()
            .focused($hasCrown)
            .digitalCrownRotation(
                $crown, from: 0, through: 100, by: 1, sensitivity: .low, isContinuous: false, isHapticFeedbackEnabled: true)
            .onChange(of: crown) {
                let turned = question.guess + max(0, crown.rounded()) * 5
                if turned != weight { host.nextWeight = turned }
            }
            .onChange(of: weight, initial: true) {
                let steps = (weight - question.guess) / 5
                if crown.rounded() != steps { crown = steps }
            }
            .onAppear { hasCrown = true }
            .accessibilityAdjustableAction { host.nextWeight = max(question.guess, weight + ($0 == .increment ? 5 : -5)) }
        WatchButton(title: "Save \(Exercise.number(weight))", place: .upper, isGo: true) { host.move { host.answer(question, weight) } }
        WatchButton(title: "Skip", place: .lower) { host.move { host.answer(question, nil) } }
    }
}

private struct ReplyScreen: View {
    @Environment(WatchHost.self) private var host
    let text: String

    var body: some View {
        // One sentence on each line.
        let lines = text.split(separator: ". ").map { $0.hasSuffix(".") ? String($0) : $0 + "." }
        HeartRate()
        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
            Words(line, lines.count == 1 ? 18 : 20, .white, .bold).at(lines.count == 1 ? 110 : 96 + CGFloat(index) * 30, width: 176)
        }
        WatchButton(title: "Next ›", place: .lower, isGo: true) { host.move { host.closeReply() } }
    }
}

private struct EndScreen: View {
    @Environment(WatchHost.self) private var host
    let session: Session
    let now: Date

    private var state: WorkoutState { session.state }

    var body: some View {
        if state.isEmpty {
            HeartRate()
            Words("Nothing logged", 22, .white, .bold).at(104)
            Words("Discard it", 16, Paint.second).at(136)
            Words("on your phone", 16, Paint.second).at(156)
        } else if let bonus = state.bonusOffer, let line = state[bonus.slots[0]] {
            offer(bonus, line)
        } else {
            let questions = host.model.verdict.questions.count
            Ring(full: 1, color: Paint.finished)
            if questions > 0 {
                Words("Saved", 32, .white, .bold).at(78)
                Words(count(state.doneCount), 17, Paint.second).at(106)
                Words(count(questions, "question"), 20, .white, .bold).at(142)
                Words("on your phone", 17).at(164)
                WatchButton(title: "Later", place: .lower) { host.move { host.model.finish() } }
            } else {
                Words("All done", 32, .white, .bold).at(78)
                Words("\(count(state.doneCount)) · \(minutes) min", 17, Paint.second).at(106)
                goingUp
                WatchButton(title: "Finish", place: .lower, isGo: true) { host.move { host.model.finish() } }
            }
        }
    }

    private var minutes: Int { max(1, Int(((state.lastEnd ?? now).timeIntervalSince(state.beginning.time) / 60).rounded())) }

    @ViewBuilder private func offer(_ bonus: Station, _ line: WorkoutState.Line) -> some View {
        if let rest = state.bonusRest, rest.end > now {
            Ring(full: rest.end.timeIntervalSince(now) / max(1, rest.end.timeIntervalSince(rest.start)), color: Paint.rest)
            Corner(text: watchClock(until: rest.end, now: now))
        } else {
            HeartRate()
        }
        Words("Main sets done", 20, .white, .bold).at(62)
        Words("Bonus: \(line.exercise.shortTitle.lowercased()) \(line.isFinding ? "" : line.exercise.shortLabel(line.weight))", 16, Paint.second).at(87)
        Words("◎ \(line.now.targetLabel)", 18, Paint.target, .bold).at(118)
        WatchButton(title: "Finish", place: .upper, isGo: true) {
            host.move {
                host.model.perform(.declinedBonus)
                if host.model.verdict.questions.isEmpty { host.model.finish() }
            }
        }
        WatchButton(title: "Start bonus", place: .lower) { host.move { host.model.perform(.startedBonus(bonus)) } }
    }

    @ViewBuilder private var goingUp: some View {
        let up = host.model.verdict.goingUp
        if up.count == 1, let weight = up[0].weight {
            Words("\(up[0].exercise.shortTitle) up to \(up[0].exercise.shortLabel(weight))", 18, Paint.finished, .bold).at(144)
        } else if up.count == 2 {
            Words("Going up", 16, Paint.finished, .bold).at(134)
            Words(up.map { "\($0.exercise.shortTitle) \($0.exercise.shortLabel($0.weight ?? 0))" }.joined(separator: " · "), 17, Paint.finished, .bold).at(156, width: 176)
        } else if up.count > 2 {
            Words("\(up.count) weights go up", 18, Paint.finished, .bold).at(144)
        }
    }
}
