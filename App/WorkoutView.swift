import SwiftUI
import WorkoutCore

struct WorkoutView: View {
    @Environment(AppHost.self) private var host
    @State private var opened: Station?

    var body: some View {
        if let session = host.phone.session {
            let state = session.state
            ScrollViewReader { scroller in
                ScrollView {
                    Group {
                        if state.phase == .ended { EndedView(session: session, opened: $opened) } else { list(session) }
                    }
                    .page()
                    .id("top")
                }
                .scrollIndicators(.hidden)
                // Only when the set changes or on coming back, never while just reading.
                .onChange(of: scrollKey(state)) {
                    withAnimation {
                        // The end starts with its questions, at the top.
                        if state.phase == .ended { scroller.scrollTo("top", anchor: .top) } else { scroller.scrollTo("current") }
                    }
                }
                .onAppear { scroller.scrollTo("current") }
            }
        }
    }

    private func scrollKey(_ state: WorkoutState) -> String {
        let phase = switch state.phase {
        case .warmUp: "warm"
        case .ready: "ready"
        case .running: "run"
        case .rest: "rest"
        case .ended: "end"
        }
        return "\(state.current?.ref.slot.rawValue ?? "") \(state.current?.ref.number ?? 0) \(phase)"
    }

    private func list(_ session: Session) -> some View {
        let state = session.state, phone = host.phone
        let question = phone.verdict.machineQuestion
        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text(state.beginning.plan.letter.title).size(23, .bold).accessibilityAddTraits(.isHeader)
                Spacer()
                TimelineView(.everyMinute) { _ in
                    Text("Done about \(Pace(phone.log.workouts).finish(state, now: phone.now()).clock)")
                        .second()
                }
            }
            StationList(done: state.order.filter(state.isDone), open: state.order.filter { !state.isDone($0) },
                        canDrag: state.running == nil && state.pick == nil, name: { title($0, state) }) { station, place in
                state.orderWarnings(in: state.order(moving: station, to: place)).first {
                    station.slots.contains($0.first) || station.slots.contains($0.then)
                }
            } move: { station, place in
                phone.perform(.ordered(state.order(moving: station, to: place)))
            } row: { station, handle in
                if state.isDone(station) {
                    DoneRow(station: station, state: state, opened: $opened,
                            question: question.flatMap { station.slots.contains($0.slot) && !station.isBonusSet ? $0 : nil })
                } else if let current = state.current, current.station == station {
                    CurrentCard(state: state, current: current, handle: handle)
                } else {
                    LaterRow(station: station, state: state, handle: handle)
                }
            }
            TextLink("End or cancel workout") { host.sheet = .end }.frame(maxWidth: .infinity)
        }
    }
}

/// A finished exercise on one line. Opens to show its sets.
struct DoneRow: View {
    @Environment(AppHost.self) private var host
    let station: Station
    let state: WorkoutState
    @Binding var opened: Station?
    var question: MachineQuestion?

    var body: some View {
        VStack(spacing: 0) {
            Button { opened = isOpen ? nil : station } label: {
                HStack(spacing: 10) {
                    Text((hasSets ? "✓ " : "") + title(station, state))
                    Spacer(minLength: 4)
                    if !station.isPair { Text(reps).second() }
                }
                .padding(.horizontal, 12).frame(minHeight: 46).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen { SetRows(station: station, state: state).padding(.horizontal, 14) }
            if let question { MachineBox(question: question) }
        }
        .cardBack()
    }

    private var isOpen: Bool { opened == station }

    private var sets: [WorkoutState.SetState] {
        station.slots.flatMap { slot in state.numbers(of: slot, in: station).compactMap { state.set(SetRef(slot, $0)) } }
    }

    private var hasSets: Bool { sets.contains { $0.performance != nil } }
    private var reps: String { sets.map { $0.performance.map { "\($0.reps)" } ?? "–" }.joined(separator: ", ") }
}

/// An exercise still to come.
private struct LaterRow: View {
    @Environment(AppHost.self) private var host
    let station: Station
    let state: WorkoutState
    let handle: DragHandle?

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                Button { host.sheet = .station(station) } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(title(station, state))\(Text(isStarted ? " (paused)" : "").foregroundStyle(Paint.second))")
                            if let late { Text("⚠ \(late.mark)").size(14, .semibold).foregroundStyle(Paint.warning) }
                        }
                        Spacer(minLength: 4)
                        Text("\(detail) ›").second().multilineTextAlignment(.trailing)
                    }
                    .frame(minHeight: 46).contentShape(.rect)
                }
                .buttonStyle(.plain)
                if late != nil && state.canPutOrderBack {
                    TextLink("Put it back") { host.phone.perform(.putOrderBack) }
                }
            }
            handle.padding(.trailing, -8)
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .cardBack()
    }

    private var late: OrderWarning? { state.lateMark(for: station) }
    private var isStarted: Bool { !station.isBonusSet && station.slots.contains { state[$0]?.isStarted ?? false } }

    private var detail: String {
        if isStarted, !station.isPair, let line = state[station.slots[0]] {
            return "\(line.doneSets.count) of \(count(line.setsPlanned))"
        }
        return summary(station, state)
    }
}

/// Finished and skipped sets. Tap one to fix it or add a note.
struct SetRows: View {
    @Environment(AppHost.self) private var host
    let station: Station
    let state: WorkoutState

    var body: some View {
        ForEach(station.slots, id: \.self) { slot in
            let line = state[slot]!, numbers = state.numbers(of: slot, in: station).filter { line.sets[$0] != nil }
            let weights = Set(line.doneSets.map(\.set.weight))
            ForEach(numbers, id: \.self) { number in
                let set = line.sets[number]!
                Button { host.sheet = .set(SetRef(slot, number)) } label: {
                    HStack(spacing: 8) {
                        Text(label(line, set, number) + (set.note.isEmpty ? "" : " ✎"))
                        Spacer(minLength: 4)
                        if let done = set.performance {
                            if weights.count > 1 || line.isFinding { Text(done.exercise.label(done.weight)).second() }
                            Text(done.label).fontWeight(.semibold).second()
                        } else if let why = set.skipReason {
                            Text("Skipped: \(why.label.lowercased())").second()
                        }
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Paint.line.frame(height: 1) }
                .accessibilityHint(set.note.isEmpty ? "" : "Has a note")
            }
        }
    }

    private func label(_ line: WorkoutState.Line, _ set: WorkoutState.SetState, _ number: Int) -> String {
        let exercise = set.performance?.exercise ?? line.exercise
        let name = station.isPair || exercise != line.exercise || station.isBonusSet
        return (name ? exercise.title : "Set") + " \(number)"
    }
}

/// "What's the next weight after 110?"
private struct MachineBox: View {
    @Environment(AppHost.self) private var host
    let question: MachineQuestion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(question.exercise.title).size(16, .bold)
                Spacer()
                if question.isGoingUp { Text("Ready to go up ↑").size(16, .bold).foregroundStyle(Paint.blue) }
            }
            Text("What's the next weight after \(Exercise.number(question.above))?").size(16, .bold)
            Flow {
                ForEach([question.guess, question.guess + 5], id: \.self) { weight in chip(Exercise.number(weight)) { host.answer(question, weight) } }
                chip("Another") { host.sheet = .otherWeight(question) }
                chip("Not sure") { host.answer(question, nil) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 14, trailing: 14))
        .overlay(alignment: .top) { Paint.line.frame(height: 1) }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button { host.move(action) } label: { Text(title).size(16, .semibold) }
            .buttonStyle(PadStyle(height: 44, isWide: false))
    }
}

extension AppHost {
    func answer(_ question: MachineQuestion, _ weight: Double?) {
        phone.perform(.answeredNextWeight(question.exercise, above: question.above, guess: question.guess, real: weight))
        if weight != nil, let session = phone.session { say(session.reply(to: question, now: phone.now())) }
    }
}
