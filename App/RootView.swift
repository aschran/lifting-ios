import SwiftUI
import WorkoutCore

struct RootView: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        @Bindable var host = host
        @Bindable var phone = host.phone
        Group {
            if host.phone.memory.isSetUp {
                VStack(spacing: 0) {
                    screen.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if host.tab != .today, host.phone.session != nil { NowBar() }
                    TabStrip()
                }
            } else {
                FirstLaunch()
            }
        }
        .size(16)
        .foregroundStyle(Paint.text)
        .background(Paint.background)
        .overlay(alignment: .top) { toast }
        .animation(.snappy(duration: 0.25), value: host.toast)
        .sheet(isPresented: Binding(get: { host.sheet != nil }, set: { if !$0 { host.sheet = nil } })) {
            if let sheet = host.sheet { SheetView(sheet: sheet).id(sheet) }
        }
        .alert("Not saved", isPresented: Binding(get: { phone.saveError != nil }, set: { if !$0 { phone.saveError = nil } })) {
            Button("OK") {}
        } message: {
            Text(phone.saveError ?? "")
        }
    }

    @ViewBuilder private var screen: some View {
        switch host.tab {
        case .today:
            if host.phone.session != nil {
                WorkoutView()
            } else if let id = host.phone.memory.nextTime, host.phone.log[id] != nil {
                NextTimeView(workout: id)
            } else {
                TodayView()
            }
        case .history: HistoryView()
        case .progress: ProgressTab()
        case .settings: SettingsView()
        }
    }

    @ViewBuilder private var toast: some View {
        if let text = host.toast {
            Text(text).size(16, .semibold).foregroundStyle(.white)
                .padding(.horizontal, 18).padding(.vertical, 11)
                .background(Color(hex: 0x0b0b0b), in: .rect(cornerRadius: 22))
                .padding(.horizontal, 16)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.updatesFrequently)
        }
    }
}

private struct TabStrip: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases) { tab in
                Button {
                    if tab == host.tab { host.historyDetail = nil }
                    host.tab = tab
                } label: {
                    VStack(spacing: 2) {
                        LineIcon(icon(tab))
                        Text(tab.rawValue).font(.system(size: 13, weight: tab == host.tab ? .bold : .regular))
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(tab == host.tab ? Paint.blue : Paint.second)
                .accessibilityAddTraits(tab == host.tab ? .isSelected : [])
            }
        }
        .padding(.top, 6)
        .background(Paint.card.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Paint.line.frame(height: 1) }
    }

    private func icon(_ tab: Tab) -> LineIcon.Kind {
        switch tab {
        case .today: .today
        case .history: .history
        case .progress: .progress
        case .settings: .settings
        }
    }
}

/// The way back to a workout from another tab.
private struct NowBar: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        if let session = host.phone.session {
            Ticking(anchor: anchor(session.state)) {
                let state = session.state, now = host.phone.now()
                Button { host.showWorkout() } label: {
                    HStack {
                        Text(left(session, now: now))
                        Spacer()
                        Text("\(right(session, now: now)) ›").monospacedDigit()
                    }
                    .size(16, .bold)
                    .padding(.horizontal, 18)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(isOver(state, now) ? .white : Paint.target)
                    .background(isOver(state, now) ? Paint.green : Paint.targetBack)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityHint("Back to your workout")
            }
        }
    }

    private func anchor(_ state: WorkoutState) -> Date {
        switch state.phase {
        case .rest(let rest): rest.end
        case .running(let running): running.start ?? state.beginning.time
        default: state.beginning.time
        }
    }

    private func isOver(_ state: WorkoutState, _ now: Date) -> Bool {
        if case .rest(let rest) = state.phase { rest.end <= now } else { false }
    }

    private func left(_ session: Session, now: Date) -> String {
        let state = session.state
        switch state.phase {
        case .running, .rest: break
        default:
            if let question = host.phone.verdict.machineQuestion { return "Next \(question.exercise.shortTitle.lowercased()) weight?" }
        }
        guard let current = state.current, let line = state[current.ref.slot] else { return "Workout" }
        return "\(line.exercise.shortTitle), set \(current.ref.number)"
    }

    private func right(_ session: Session, now: Date) -> String {
        let state = session.state
        switch state.phase {
        case .running(let running): return running.start.map { clockText(since: $0, now: now) } ?? "Lifting"
        case .rest(let rest): return (rest.end <= now ? "Rest over " : "Rest ") + clockText(until: rest.end, now: now)
        case .ended:
            if state.isEmpty { return "Nothing logged" }
            let questions = host.phone.verdict.questions.count
            return questions > 0 ? count(questions, "question") : "All done"
        default: return ""
        }
    }
}
