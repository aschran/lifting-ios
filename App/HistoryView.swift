import Charts
import SwiftUI
import WorkoutCore

struct HistoryView: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                if let id = host.historyDetail, let workout = host.phone.log[id] {
                    HistoryDetail(workout: workout)
                } else {
                    Text("History").size(23, .bold).accessibilityAddTraits(.isHeader)
                    if host.phone.log.workouts.isEmpty { Text("Your workouts will be listed here.").second() }
                    LazyVStack(spacing: 11) {
                        ForEach(host.phone.log.workouts.reversed()) { workout in
                            ListLine(workout.workout.title, detail: workout.day == host.phone.today ? "Today" : workout.day.medium) {
                                host.historyDetail = workout.id
                            }
                        }
                    }
                }
            }
            .page()
        }
        .id(host.historyDetail)
    }
}

/// A line that leads somewhere.
struct ListLine: View {
    let title: String
    let detail: String
    let action: () -> Void

    init(_ title: String, detail: String = "", action: @escaping () -> Void) {
        self.title = title
        self.detail = detail
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).size(16, .bold)
                Spacer()
                Text("\(detail) ›").second()
            }
            .padding(12).frame(minHeight: 46).cardBack().contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

private struct HistoryDetail: View {
    @Environment(AppHost.self) private var host
    let workout: WorkoutFile
    @State private var heartRate: Int?

    var body: some View {
        TextLink("‹ History") { host.historyDetail = nil }
        Text(workout.workout.title).size(23, .bold).accessibilityAddTraits(.isHeader)
        Text("\(workout.day == host.phone.today ? "Today" : workout.day.medium) · \(workout.minutes) min"
            + (heartRate.map { " · average ♥ \($0)" } ?? "")).second()
            .task {
                heartRate = host.isDemo ? 112 : await host.health.averageHeartRate(from: workout.started.date, to: workout.ended.date)
            }
        if let why = workout.endedEarly { Text("Ended early: \(why.label.lowercased())").second() }
        ForEach(workout.exercises.filter { !$0.sets.isEmpty || !$0.pain.isEmpty }) { exercise($0) }
    }

    private func exercise(_ record: ExerciseRecord) -> some View {
        let done = record.sets.filter(\.isDone)
        let names = done.map(\.exercise).reduce(into: [Exercise]()) { if !$0.contains($1) { $0.append($1) } }
        let kinds = Set(done.map { "\($0.exercise.id) \($0.weight ?? 0)" })
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text((names.isEmpty ? [record.planned.exercise] : names).map(\.title).joined(separator: ", then ")).size(16, .bold)
                Spacer()
                if kinds.count == 1, let first = done.first, let weight = first.weight { Text(first.exercise.label(weight)).size(16, .bold) }
            }
            .frame(minHeight: 40)
            ForEach(record.pain.indices, id: \.self) { index in
                let pain = record.pain[index]
                Text("\(pain.exercise.title) hurt: \(pain.place == .lowerBack ? "lower back" : "somewhere else")").size(15).second()
            }
            ForEach(record.sets) { set in
                Button { host.sheet = .oldSet(workout.id, record.slot, set.number) } label: {
                    HStack(spacing: 8) {
                        Text((set.bonus == true ? "Bonus" : "Set \(set.number)") + (set.note == nil ? "" : " ✎"))
                        Spacer()
                        if kinds.count > 1, let weight = set.weight { Text(set.exercise.label(weight)).second() }
                        Text(set.label).fontWeight(set.isDone ? .semibold : .regular).second()
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) { Paint.line.frame(height: 1) }
                if let note = set.note { Text(note).size(15).second().padding(.bottom, 8) }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 4)
        .cardBack()
    }
}

/// Fixes a set or note of an earlier workout.
struct OldSetSheet: View {
    @Environment(AppHost.self) private var host
    let workout: UUID
    let slot: Slot
    let number: Int
    @State private var weight: Double?
    @State private var reps: Int?
    @State private var repsLeft: Int?
    @State private var note: String?

    var body: some View {
        if let record = host.phone.log[workout]?[slot], let set = record.sets.first(where: { $0.number == number }) {
            SheetTitle("\(set.exercise.title), set \(number)")
            if set.isDone {
                SetEditor(exercise: set.exercise, weight: Binding(get: { weight ?? set.weight ?? 0 }, set: { weight = $0 }),
                          reps: Binding(get: { reps ?? set.reps ?? 0 }, set: { reps = $0 }),
                          repsLeft: Binding(get: { repsLeft ?? set.repsLeft }, set: { repsLeft = $0 }))
            } else {
                Text(set.label).second()
            }
            NoteField(note: Binding(get: { note ?? set.note ?? "" }, set: { note = $0 }))
            Pad("Save", look: .go) {
                let changed = host.phone.correct(workout, slot, number, weight: weight ?? set.weight, reps: reps ?? set.reps,
                                                 repsLeft: repsLeft ?? set.repsLeft, note: note ?? set.note ?? "")
                host.sheet = nil
                if changed { host.say("This changed your next weight") }
            }
            Color.clear.frame(height: 0).onDisappear { keepNote() }
        }
    }
}

extension OldSetSheet {
    /// Also when the sheet was swiped away.
    private func keepNote() {
        guard let note = note?.trimmingCharacters(in: .whitespacesAndNewlines),
              let set = host.phone.log[workout]?[slot]?.sets.first(where: { $0.number == number }), note != set.note ?? "" else { return }
        _ = host.phone.correct(workout, slot, number, weight: set.weight, reps: set.reps, repsLeft: set.repsLeft, note: note)
    }
}

struct ProgressTab: View {
    @Environment(AppHost.self) private var host
    @State private var slot: Slot?

    var body: some View {
        let all = Program.slots.map(\.slot).filter { ProgressSummary(host.phone.log, $0) != nil }
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                Text("Progress").size(23, .bold).accessibilityAddTraits(.isHeader)
                if let slot = slot ?? all.first, let summary = ProgressSummary(host.phone.log, slot) {
                    Menu {
                        ForEach(all, id: \.self) { other in Button(ProgressSummary.title(other)) { self.slot = other } }
                    } label: {
                        HStack {
                            Text(ProgressSummary.title(slot))
                            Spacer()
                            Image(systemName: "chevron.down")
                        }
                        .padding(12).frame(minHeight: 46).cardBack().contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    Text(summary.words).size(20, .bold)
                    chart(summary)
                    Text("Each dot is one workout.").second()
                } else {
                    Text("After your first workout, each exercise's weight over time is shown here.").second()
                }
            }
            .page()
        }
    }

    private func chart(_ summary: ProgressSummary) -> some View {
        let weights = summary.points.map(\.weight), low = weights.min() ?? 0, high = weights.max() ?? 0
        let room = max(5, (high - low) * 0.25)
        let days = summary.points.map(\.day.number), first = days.min()!, last = days.max()!
        return Chart(summary.points) { point in
            LineMark(x: .value("Day", point.day.number), y: .value("Weight", point.weight))
                .interpolationMethod(.stepEnd).foregroundStyle(Paint.blue)
            PointMark(x: .value("Day", point.day.number), y: .value("Weight", point.weight)).foregroundStyle(Paint.blue)
                .accessibilityLabel(point.day.medium).accessibilityValue(summary.exercise.label(point.weight))
        }
        .chartYScale(domain: (low - room)...(high + room))
        // Without this, the axis starts at day zero, and every dot ends up at the right edge.
        .chartXScale(domain: first == last ? first - 1...last + 1 : first...last, range: .plotDimension(padding: 8))
        .chartXAxis {
            AxisMarks(values: first == last ? [first] : [first, last]) { value in
                AxisValueLabel(anchor: first == last ? .top : value.index == 0 ? .topLeading : .topTrailing) {
                    if let number = value.as(Int.self) { Text(CalendarDay(number: number).short) }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: low == high ? [low] : [low, high]) { value in
                AxisGridLine()
                AxisValueLabel { if let weight = value.as(Double.self) { Text(summary.exercise.label(weight)) } }
            }
        }
        .frame(height: 200)
    }
}
