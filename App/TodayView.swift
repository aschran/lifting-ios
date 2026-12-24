import SwiftUI
import WorkoutCore

struct TodayView: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        let phone = host.phone, preview = phone.preview
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text(phone.letter.title).size(23, .bold).accessibilityAddTraits(.isHeader)
                    Spacer()
                    TimelineView(.everyMinute) { _ in
                        Text("Done about \(finishText(preview))").second()
                    }
                }
                notices
                StationList(done: [], open: phone.order, canDrag: true, name: { title($0, preview) }) { station, place in
                    let new = preview.order(moving: station, to: place)
                    return OrderWarning.broken(in: new).first {
                        station.slots.contains($0.first) || station.slots.contains($0.then)
                    }
                } move: { station, place in
                    phone.reorderToday(preview.order(moving: station, to: place))
                } row: { station, handle in
                    TodayRow(station: station, preview: preview, handle: handle)
                }
                ForEach(phone.plan.slots.filter { $0.prescription == nil }, id: \.slot) { skipped in
                    Text(skipped.change ?? "").size(15).second()
                }
                if !phone.cuts.isEmpty {
                    HStack {
                        Text("Cut today: \(phone.cuts.map(cutName).joined(separator: ", "))").second()
                        Spacer()
                        TextLink("Undo") { phone.undoCuts() }
                    }
                }
                if phone.canPutTodayBack { TextLink("Put the order back") { phone.putTodayBack() } }
                explanations
                Pad.big("Start workout") { start() }.accessibilityIdentifier("start-workout")
                HStack {
                    TextLink("Short on time?") { host.sheet = .shortOnTime }
                    Spacer()
                    TextLink("Different workout") { host.sheet = .days }
                }
                Pad("Report back pain") { host.sheet = .backPain }
                if phone.photosAreDue { photos }
            }
            .page()
        }
        .scrollIndicators(.hidden)
    }

    private func start() {
        host.phone.start()
        guard host.phone.session != nil, !host.isDemo else { return }
        host.openWatchAndAsk()
    }

    private func finishText(_ preview: WorkoutState) -> String {
        Pace(host.phone.log.workouts).finish(preview, now: host.phone.now()).clock
    }

    private func cutName(_ cut: Program.Cut) -> String {
        switch cut {
        case .exercise(let slot): Program.rules(for: slot).exercise.inSentence + "s"
        case .lastSet(let slot): "last \(Program.rules(for: slot).exercise.inSentence) set"
        }
    }

    // MARK: Above the list

    @ViewBuilder private var notices: some View {
        let phone = host.phone
        if phone.waiting > 0 && (!phone.hasKey || phone.memory.problem != nil) {
            Button { host.sheet = .log } label: {
                HStack {
                    Text("\(count(phone.waiting, "workout")) waiting to upload")
                    Spacer()
                    Text(phone.hasKey ? "See why ›" : "Set up ›").second()
                }
                .padding(12).frame(minHeight: 46).cardBack().contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        if phone.keyEndsSoon { notice("Your GitHub key ends soon", "Replace it so workouts keep uploading.", "Replace the key") { host.sheet = .replaceKey } }
        if phone.unreadableFiles > 0 {
            Text("\(count(phone.unreadableFiles, "file")) couldn't be read. Nothing was deleted.").foregroundStyle(Paint.warning)
        }
        if phone.unreadableInLog > 0 {
            Text("\(count(phone.unreadableInLog, "file")) in your log couldn't be read. Nothing was deleted. A newer version of the app may help.")
                .foregroundStyle(Paint.warning)
        }
        if let id = phone.memory.leftover.first, let workout = phone.log[id] {
            notice("Questions from an earlier workout", "For your next \(workout.workout.rawValue) workout. No rush.", "Answer now") {
                host.sheet = .leftover(id)
            }
        }
        ForEach(phone.backBreaks.breaks, id: \.0) { exercise, until in
            Text("\(exercise == .squat ? "Belt squats" : "Hip thrusts") until \(until.short), for your back.").second()
        }
        if phone.plan.asksAboutBack {
            VStack(alignment: .leading, spacing: 9) {
                Text("Does your lower back hurt today?").size(16, .bold)
                Choices(options: [(false, "No"), (true, "Yes")], selected: phone.backHurts) {
                    // Tapping again clears it, because a blank answer is allowed.
                    phone.backHurts = phone.backHurts == $0 ? nil : $0
                }
            }
            .panel()
        }
    }

    private func notice(_ title: String, _ detail: String, _ button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).size(16, .bold)
            Text(detail).second()
            Pad(button, look: .inPanel, action: action)
        }
        .panel()
    }

    /// Lighter comebacks and gentle starts, in a sentence each.
    @ViewBuilder private var explanations: some View {
        let plans = host.phone.plan.slots.compactMap(\.prescription)
        let lighter = plans.filter { $0.reason.contains("weeks off") }
        if lighter.count > 1 {
            explanation("Lighter today", "It's been a while, so some weights are lighter or need finding again. It's for one workout.")
        } else if let only = lighter.first {
            explanation(only.exercise.title, only.reason)
        }
        ForEach(plans.filter { $0.reason.contains("Gentle start") }, id: \.exercise) { plan in
            explanation("\(plan.exercise.title): easing in", "\(count(plan.sets)) with \(repsLeftLabel(plan.repsLeft)) RIR for now.")
        }
        ForEach(plans.filter { $0.isComingBackFromPain && !$0.reason.contains("weeks off") && !$0.reason.contains("Gentle start") }, id: \.exercise) { plan in
            explanation(plan.exercise.title, plan.reason.components(separatedBy: " No fourth set")[0])
        }
        if plans.contains(where: { $0.reason.contains("No fourth set") }) {
            explanation("Fewer sets for now", "No fourth sets for two weeks.")
        }
    }

    private func explanation(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).size(16, .bold)
            Text(detail).size(15).second()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .cardBack()
    }

    private var photos: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Progress photos").size(16, .bold)
            Text("Take three: front, side and back. Use the same place and light every time.")
            HStack(spacing: 8) {
                Pad("Next week", look: .inPanel) { host.phone.photosNextWeek() }
                Pad("Done", look: .inPanel) { host.phone.photosTaken() }
            }
        }
        .panel()
    }
}

private struct TodayRow: View {
    @Environment(AppHost.self) private var host
    let station: Station
    let preview: WorkoutState
    let handle: DragHandle?

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(title(station, preview) + (isReplaced && !isForGood ? ", for now" : ""))
                    if isUp { Text("↑").size(16, .bold).foregroundStyle(Paint.blue).accessibilityLabel("New weight") }
                }
                if let late = preview.lateMark(for: station) {
                    Text("⚠ \(late.mark)").size(14, .semibold).foregroundStyle(Paint.warning)
                }
            }
            Spacer(minLength: 4)
            Text(summary(station, preview)).second().multilineTextAlignment(.trailing)
            handle.padding(.trailing, -8)
        }
        .padding(.leading, 12).padding(.trailing, 8)
        .frame(minHeight: 46)
        .cardBack()
        .accessibilityElement(children: .contain)
    }

    private var isReplaced: Bool {
        station.slots.contains { slot in preview[slot].map { $0.exercise != Program.rules(for: slot).exercise } ?? false }
    }

    private var isForGood: Bool { station.slots.contains { preview[$0]?.plan.change?.contains("for good") ?? false } }

    /// Heavier than the last time this workout was done.
    private var isUp: Bool {
        !station.isBonusSet && station.slots.contains { slot in
            guard let line = preview[slot], let new = line.now.weight,
                  let last = host.phone.log.lastTime(slot, line.exercise)?.sets.compactMap(\.weight).max() else { return false }
            return new > last
        }
    }
}

extension View {
    /// A box with a question or a notice.
    func panel(_ color: Color = Paint.panel) -> some View {
        frame(maxWidth: .infinity, alignment: .leading).padding(12).background(color, in: .rect(cornerRadius: 16))
    }
}

extension Date {
    /// "7:20"
    var clock: String { formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)).minute()) }
}

extension CalendarDay {
    private var date: Date {
        let parts = description.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) ?? .now
    }

    /// "Tue, Dec 15"
    var medium: String { date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) }
    /// "Dec 15"
    var short: String { date.formatted(.dateTime.month(.abbreviated).day()) }
}
