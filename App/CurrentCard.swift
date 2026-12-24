import SwiftUI
import WorkoutCore

/// The exercise being done, with a box for the next set.
struct CurrentCard: View {
    @Environment(AppHost.self) private var host
    let state: WorkoutState
    let current: WorkoutState.Current
    let handle: DragHandle?

    private var station: Station { current.station }
    private var line: WorkoutState.Line { state[current.ref.slot]! }
    private var isPair: Bool { station.isPair }
    private var isRunning: Bool { state.running != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(title(station, state)).size(23, .bold).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                handle.padding(.trailing, -8)
            }
            if state.pick != nil, let planned = state.planned, planned.ref.slot != current.ref.slot, let next = state[planned.ref.slot] {
                HStack {
                    Text("One set, then \(next.exercise.inSentence)").second()
                    Spacer()
                    if !isRunning { TextLink("Go back") { host.phone.perform(.picked(nil)) } }
                }
            }
            if let late = state.lateMark(for: station) { Text("⚠ \(late.mark)").size(14, .semibold).foregroundStyle(Paint.warning) }
            if line.isFinding { Text("Finding your weight").size(14, .semibold).foregroundStyle(Paint.blue) }
            if !isPair { WeightAndTarget(line: line) }
            SetRows(station: station, state: state)
            if !line.isStarted && !station.isBonus { LastTime(slot: current.ref.slot, exercise: line.exercise) }
            box.id("current")
            footer
        }
        .padding(14)
        .cardBack(radius: 22)
    }

    private var setTitle: String {
        if station.isBonusSet { return "Bonus set" }
        return isPair ? "\(line.exercise.title), set \(current.ref.number)" : "Set \(current.ref.number)"
    }

    // MARK: The box for the next set

    @ViewBuilder private var box: some View {
        VStack(alignment: .leading, spacing: 9) {
            switch state.phase {
            case .running(let running): lifting(running)
            case .rest(let rest): resting(rest)
            case .warmUp(let sets):
                warmUp(sets)
                startButtons(isEarly: false, isLocked: false)
            case .ready, .ended:
                heading("")
                startButtons(isEarly: false, isLocked: false)
            }
        }
        .panel()
    }

    @ViewBuilder private func heading(_ right: String) -> some View {
        HStack {
            Text(setTitle).size(16, .bold)
            Spacer()
            Text(right).second()
        }
        if isPair { WeightAndTarget(line: line) }
        if let advice = line.findingAdvice { Text(advice).size(16, line.doneSets.isEmpty ? .regular : .semibold) }
    }

    private func warmUp(_ sets: [Program.WarmUp]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Warm-up").size(16, .bold)
            if let advice = line.findingAdvice { Text(advice) }
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(sets.enumerated()), id: \.offset) { _, set in
                        Text(set.weight == 0 ? "\(set.reps) easy reps" : "\(Exercise.number(set.weight)) lb × \(set.reps)").size(19, .bold)
                    }
                }
                Spacer()
                Pad("Done ✓", look: .inPanel, height: 56) {
                    host.move { host.phone.perform(.warmedUp(current.ref.slot)) }
                }
                .frame(width: 118)
                .accessibilityLabel("Warm-up done")
            }
        }
    }

    private func resting(_ rest: WorkoutState.Rest) -> some View {
        Ticking(anchor: rest.end) {
            let now = host.phone.now(), isOver = rest.end <= now
            VStack(alignment: .leading, spacing: 9) {
                heading(isOver ? "Rest over" : "Rest")
                Text(clockText(until: rest.end, now: now))
                    .size(56, .bold).monospacedDigit()
                    .foregroundStyle(isOver ? Paint.green : Paint.blue)
                    .frame(maxWidth: .infinity)
                startButtons(isEarly: !isOver, isLocked: rest.isLocked(at: now))
            }
        }
    }

    /// Start always stays in the same place. It turns green only when rest is over.
    private func startButtons(isEarly: Bool, isLocked: Bool) -> some View {
        VStack(spacing: 9) {
            Pad.big(isEarly ? "Start early" : "Start \(isPair ? line.exercise.inSentence : station.isBonusSet ? "bonus set" : "set \(current.ref.number)")",
                    look: isEarly ? .inPanel : .go) {
                host.move { host.phone.startSet(timed: true) }
            }
            .accessibilityIdentifier("start-set")
            Pad("Already did it", look: .inPanel) { host.move { host.phone.startSet(timed: false) } }
        }
        .disabled(isLocked)
    }

    private func lifting(_ running: WorkoutState.Running) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(setTitle).size(16, .bold)
                Spacer()
                TextLink("Undo start", icon: .undo) { host.move { host.phone.perform(.undidStart) } }
                Spacer()
                if let start = running.start {
                    Ticking(anchor: start) { Text(clockText(since: start, now: host.phone.now())).size(16, .bold).monospacedDigit() }
                } else {
                    Text("Not timed").size(16, .bold)
                }
            }
            if isPair { WeightAndTarget(line: line) }
            PlusMinus(noun: "reps", change: { host.phone.draftReps = max(0, host.phone.draftReps + $0); host.phone.changed() }) {
                Text("\(host.phone.draftReps)").size(46, .bold).monospacedDigit().contentTransition(.numericText())
                    .accessibilityLabel("\(host.phone.draftReps) reps")
            }
            Text("RIR. Tapping saves.").second()
            HStack(spacing: 6) {
                ForEach(0..<5) { left in
                    Button { host.move { host.phone.log(repsLeft: left) } } label: { Text(repsLeftLabel(left)).size(20, .semibold).lineLimit(1).minimumScaleFactor(0.5).padding(.horizontal, -8) }
                        .buttonStyle(PadStyle(look: .inPanel, height: 54))
                        .overlay {
                            if left == line.now.repsLeft { RoundedRectangle(cornerRadius: 13).strokeBorder(Paint.blue, lineWidth: 3) }
                        }
                        .accessibilityLabel("\(left == 4 ? "4 or more" : "\(left)") reps in reserve\(left == line.now.repsLeft ? ", target" : "")")
                        .accessibilityIdentifier("rir-\(left)")
                }
            }
        }
    }

    // MARK: Below the box

    private var footer: some View {
        HStack {
            if let other = station.slots.first(where: { $0 != current.ref.slot && !(state[$0]?.isDone ?? true) }), let otherLine = state[other] {
                TextLink(isRunning ? "This set is \(otherLine.exercise.inSentence)" : "Do \(otherLine.exercise.inSentence) instead") {
                    if isRunning {
                        host.phone.perform(.reassigned(SetRef(other, otherLine.unresolved[0])))
                    } else {
                        host.phone.perform(.picked(other))
                    }
                }
            } else {
                Text(whatFollows).second()
            }
            Spacer()
            TextLink("Something wrong?") { host.sheet = .wrong }
        }
    }

    private var whatFollows: String {
        let left = line.unresolved.filter { $0 > current.ref.number }
        guard let first = left.first, !station.isBonusSet, let last = left.last else { return "Last set" }
        return left.count == 1 ? "Set \(first)" : left.count == 2 ? "Sets \(first) and \(last)" : "Sets \(first) to \(last)"
    }
}

/// The weight, which can be tapped, and the target. Equally prominent.
private struct WeightAndTarget: View {
    @Environment(AppHost.self) private var host
    let line: WorkoutState.Line

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { content }
            VStack(spacing: 8) { content }
        }
    }

    @ViewBuilder private var content: some View {
        Button { host.sheet = .weight(line.slot, hurting: nil) } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text("Weight ✎").size(13, .semibold).second()
                Text(line.exercise.label(line.weight)).size(20, .bold).lineLimit(1)
            }
            .padding(.horizontal, 11).padding(.vertical, 7)
            .background(Paint.button, in: .rect(cornerRadius: 12))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("Weight, \(line.exercise.label(line.weight)). Change")
        VStack(alignment: .leading, spacing: 1) {
            Text("◎ Target").size(13, .semibold)
            Text(line.now.targetLabel).size(20, .bold).lineLimit(1).fixedSize()
        }
        .foregroundStyle(Paint.target)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11).padding(.vertical, 7)
        .background(Paint.targetBack, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.now.spokenTarget)
    }
}

/// Before an exercise's first set.
private struct LastTime: View {
    @Environment(AppHost.self) private var host
    let slot: Slot
    let exercise: Exercise

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Last time").size(16, .bold)
            row(slot)
            if exercise == .bench { row(slot == .benchB ? .benchD : .benchB).second() }
        }
        .padding(.top, 8)
        .overlay(alignment: .top) { Paint.line.frame(height: 1) }
    }

    private func row(_ slot: Slot) -> some View {
        let last = host.phone.log.lastTime(slot, exercise)
        let day = exercise == .bench ? "\(Program.rules(for: slot).letter.rawValue) · " : ""
        return HStack {
            Text(day + (last?.day.medium ?? "Not yet"))
            Spacer()
            if let last { Text(sets(last.sets)) }
        }
    }

    private func sets(_ sets: [SetRecord]) -> String {
        let weights = Set(sets.compactMap(\.weight))
        if weights.count == 1 {
            return "\(exercise.label(weights.first!)): " + sets.map { "\($0.reps ?? 0)" }.joined(separator: ", ")
        }
        return sets.map { "\(exercise.shortLabel($0.weight ?? 0)) × \($0.reps ?? 0)" }.joined(separator: ", ")
    }
}
