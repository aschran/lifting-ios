import SwiftUI
import WorkoutCore

/// After the last set: questions with their usual answers chosen, then Finish.
struct EndedView: View {
    @Environment(AppHost.self) private var host
    let session: Session
    @Binding var opened: Station?

    private var state: WorkoutState { session.state }

    var body: some View {
        let phone = host.phone, now = phone.now()
        VStack(alignment: .leading, spacing: 11) {
            if state.isEmpty {
                Text("Nothing logged").size(23, .bold)
                Text("You skipped everything, so there's nothing to save. \(state.beginning.plan.letter.title) stays next.")
                Pad.big("Discard this workout") { phone.perform(.deleted) }
                undoEnd
                doneRows
            } else {
                let questions = session.questions(now: now)
                Text(questions.isEmpty ? "All done" : count(questions.count, "quick question")).size(23, .bold)
                    .accessibilityAddTraits(.isHeader)
                Text("\(count(state.doneCount)) · \(minutes) min · saved").second()
                QuestionBoxes(questions: questions, file: state.file(app: "", now: now)) { answer(questions, $0) }
                undoEnd
                doneRows
                Pad.big("Finish") { host.move { phone.finish() } }.accessibilityIdentifier("finish")
                if let bonus = state.bonusOffer { offer(bonus) }
                TextLink("Delete this workout") { host.sheet = .delete }.frame(maxWidth: .infinity)
            }
        }
    }

    private var minutes: Int { max(1, Int(((state.lastEnd ?? state.beginning.time).timeIntervalSince(state.beginning.time) / 60).rounded())) }

    @ViewBuilder private var undoEnd: some View {
        if state.endedEarly != nil { TextLink("Undo ending early") { host.phone.perform(.undidEnd) } }
    }

    private var doneRows: some View {
        let question = session.machineQuestion(now: host.phone.now())
        return VStack(spacing: 8) {
            ForEach(state.order.filter(state.isDone)) { station in
                DoneRow(station: station, state: state, opened: $opened,
                        question: question.flatMap { station.slots.contains($0.slot) && !station.isBonusSet ? $0 : nil })
            }
        }
    }

    private func answer(_ questions: [EndQuestion], _ answer: EndAnswer) {
        switch answer {
        case .pain(let slot, let exercise, let felt): host.phone.perform(.answeredPain(slot, exercise, felt))
        case .weight(let slot, let exercise, let choice): host.phone.perform(.answeredWeight(slot, exercise, choice))
        case .fourthSets(let skip): host.phone.perform(.answeredFourthSets(skip: skip))
        }
    }

    private func offer(_ station: Station) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Bonus, if you have time").size(16, .bold)
                Spacer()
                if let rest = state.bonusRest {
                    Ticking(anchor: rest.end) {
                        if rest.end > host.phone.now() {
                            Text("Rest \(clockText(until: rest.end, now: host.phone.now()))").monospacedDigit().second()
                        }
                    }
                }
            }
            HStack {
                Text(title(station, state).replacingOccurrences(of: "Bonus: ", with: "").capitalizedFirst)
                Spacer()
                Text(summary(station, state)).size(16, .bold)
            }
            Pad("Start bonus") { host.move { host.phone.perform(.startedBonus(station)) } }
        }
        .padding(12)
        .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color(hex: 0x9aa1ae), style: StrokeStyle(lineWidth: 2, dash: [6, 5])) }
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

enum EndAnswer {
    case pain(Slot, Exercise, Pain.PainFree)
    case weight(Slot, Exercise, WeightAnswer)
    case fourthSets(Bool)
}

/// The end questions, for a workout going on or an earlier one. What's chosen already counts.
struct QuestionBoxes: View {
    let questions: [EndQuestion]
    let file: WorkoutFile
    let answer: (EndAnswer) -> Void

    var body: some View {
        ForEach(questions) { question in
            VStack(alignment: .leading, spacing: 9) {
                switch question {
                case .pain(let slot, let exercise, let hurtAt, let switched): pain(slot, exercise, hurtAt, switched)
                case .weight(let slot, let exercise, let used, let recommended, _): weight(slot, exercise, used, recommended)
                case .fourthSets(let slipping):
                    Text("\(names(slipping)) have all lost reps two workouts in a row. Skip the 4th squat and bench sets for two weeks?")
                        .size(16, .bold)
                    Choices(options: [(true, "Yes"), (false, "No, keep them")], selected: file.skipFourthSets ?? false) { answer(.fourthSets($0)) }
                }
            }
            .panel(Paint.card)
        }
    }

    private func names(_ exercises: [Exercise]) -> String {
        let all = exercises.enumerated().map { $0.offset == 0 ? $0.element.title : $0.element.inSentence }
        return all.dropLast().joined(separator: ", ") + " and " + (all.last ?? "")
    }

    @ViewBuilder private func pain(_ slot: Slot, _ exercise: Exercise, _ hurtAt: Double?, _ switched: Bool) -> some View {
        let now = file[slot]?.lighterWeight.first { $0.exercise == exercise }
        let suggested = hurtAt.map { Finding.lighter(exercise, than: $0) } ?? 0
        Text("\(exercise.title) hurt, so you \(switched ? "switched" : "stopped"). Did a lighter weight feel fine?").size(16, .bold)
        Choices(options: [(ExerciseRecord.FeltFine.yes, "Yes"), (.no, "No"), (.notTried, "Didn't try")], selected: now?.feltFine ?? .notTried) {
            switch $0 {
            case .yes: answer(.pain(slot, exercise, .weight(suggested)))
            case .no: answer(.pain(slot, exercise, .none))
            case .notTried: answer(.pain(slot, exercise, .notTried))
            }
        }
        if now?.feltFine == .yes, let weight = now?.weight {
            Text("Which weight?")
            PlusMinus(noun: "weight", change: { step in
                let new = weight + Double(step) * Finding.step(exercise)
                // Only a weight below the one that hurt counts.
                guard new >= Finding.lightest(exercise), hurtAt.map({ new < $0 }) ?? true else { return }
                answer(.pain(slot, exercise, .weight(new)))
            }) { Text(exercise.label(weight)).size(30, .bold) }
        }
    }

    @ViewBuilder private func weight(_ slot: Slot, _ exercise: Exercise, _ used: Double, _ recommended: Double) -> some View {
        let chosen = file[slot]?.changedWeight.first { $0.exercise == exercise }?.nextTime
        // Barbells, chin-ups and hip extensions can always be loaded, so only machines can lack a weight.
        let canBeMissing = !exercise.isBarbell && !exercise.isBodyweight
        Text("You used \(exercise.shortLabel(used)) on \(exercise.inSentence), not \(exercise.shortLabel(recommended)). Next time?").size(16, .bold)
        Choices(options: [(WeightAnswer.backToPlan, "Back to \(exercise.shortLabel(recommended))"), (.keep, "\(exercise.shortLabel(used)) again")]
                    + (canBeMissing ? [(.notAvailable, "\(exercise.shortLabel(recommended)) isn't available")] : []),
                selected: chosen) { answer(.weight(slot, exercise, $0)) }
    }
}

/// Every exercise's next weight, with a reason. Optional to read.
struct NextTimeView: View {
    @Environment(AppHost.self) private var host
    let workout: UUID

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 11) {
                Text("Next time").size(23, .bold).accessibilityAddTraits(.isHeader)
                Text("You don't have to read this. Tap one to change it.").second()
                ForEach(host.phone.log.nextTime(after: workout)) { next in
                    Button { host.sheet = .nextTime(next, workout) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(next.exercise.title).size(16, .bold)
                                Spacer()
                                Text(next.headline).size(16, .bold).foregroundStyle(next.upFrom == nil ? Paint.text : Paint.blue)
                            }
                            Text(next.reason).size(15).second().multilineTextAlignment(.leading)
                        }
                        .padding(.horizontal, 13).padding(.vertical, 11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .cardBack().contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Pad("OK", look: .go) { host.phone.closeNextTime() }.accessibilityIdentifier("next-time-ok")
            }
            .page()
        }
        .scrollIndicators(.hidden)
    }
}

extension NextTime {
    var headline: String {
        if isPaused { return "Paused" }
        guard let weight else { return "Find it" }
        if let upFrom { return "\(exercise.shortLabel(upFrom)) → \(exercise.shortLabel(weight)) ↑" }
        return exercise.label(weight)
    }
}
