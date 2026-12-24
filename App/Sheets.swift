import SwiftUI
import WorkoutCore

enum SkipWhat: Hashable {
    case one(SetRef), rest(Slot), everything
}

/// Pain that is being reported, and the weight that hurt.
struct Hurting: Hashable {
    var place: Pain.Place
    var weight: Double
    /// The set that hurt, if it was reported there.
    var set: Int?
}

/// Everything that slides up from the bottom.
enum Sheet: Hashable {
    case weight(Slot, hurting: Hurting?)
    case set(SetRef)
    case station(Station)
    /// About the current exercise, or about a finished set.
    case hurts(SetRef?)
    case wrong, busy, skip, shortOnTime, end, delete
    case why(SkipWhat)
    case otherWeight(MachineQuestion)
    // Outside a workout
    case days, backPain, backEarlier, backAdvice
    case myWeights
    case baseWeight(Slot, Exercise)
    case log, replaceKey, disconnect
    case leftover(UUID)
    case nextTime(NextTime, UUID)
    case oldSet(UUID, Slot, Int)

    var needsWorkout: Bool {
        switch self {
        case .weight, .set, .station, .wrong, .hurts, .busy, .skip, .end, .delete, .why, .otherWeight: true
        default: false
        }
    }

    var isAboutCurrentExercise: Bool {
        switch self {
        case .station, .wrong, .busy, .skip, .end, .why: true
        case .hurts(let ref): ref == nil
        case .weight(_, let hurting): hurting != nil
        default: false
        }
    }
}

struct SheetView: View {
    @Environment(AppHost.self) private var host
    let sheet: Sheet
    @State private var height: CGFloat = 420

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) { content }
                .padding(.horizontal, 16).padding(.top, 18).padding(.bottom, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .overlay(alignment: .top) { Toast() }
        .scrollBounceBehavior(.basedOnSize)
        .size(16)
        .foregroundStyle(Paint.text)
        .presentationDetents(isTall ? [.large] : [.height(height), .large])
        .presentationBackground(Paint.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.light)
    }

    private var isTall: Bool {
        switch sheet {
        case .myWeights, .log, .replaceKey, .leftover, .set, .oldSet: true
        default: false
        }
    }

    @ViewBuilder private var content: some View {
        switch sheet {
        case .weight(let slot, let hurting): WeightSheet(slot: slot, hurting: hurting)
        case .set(let ref): SetSheet(ref: ref)
        case .station(let station): StationSheet(station: station)
        case .wrong: WrongSheet()
        case .hurts(let ref):
            if let ref, let state = host.phone.session?.state, !state.canStillChange(ref) { HurtAfterwardsSheet(ref: ref) } else { HurtsSheet(ref: ref) }
        case .busy: BusySheet()
        case .skip: SkipSheet()
        case .why(let what): WhySheet(what: what)
        case .shortOnTime: ShortSheet()
        case .end: EndSheet()
        case .delete: DeleteSheet()
        case .otherWeight(let question): OtherWeightSheet(question: question)
        case .days: DaysSheet()
        case .backPain: BackPainSheet()
        case .backEarlier: BackEarlierSheet()
        case .backAdvice: BackAdviceSheet()
        case .myWeights: MyWeightsSheet()
        case .baseWeight(let slot, let exercise): BaseWeightSheet(slot: slot, exercise: exercise)
        case .log: LogSheet()
        case .replaceKey: ReplaceKeySheet()
        case .disconnect: DisconnectSheet()
        case .leftover(let id): LeftoverSheet(workout: id)
        case .nextTime(let next, let id): NextTimeSheet(next: next, workout: id)
        case .oldSet(let id, let slot, let number): OldSetSheet(workout: id, slot: slot, number: number)
        }
    }
}

struct SheetTitle: View {
    @Environment(AppHost.self) private var host
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        HStack {
            Text(text).size(23, .bold).accessibilityAddTraits(.isHeader)
            Spacer()
            Button { host.sheet = nil } label: {
                Image(systemName: "xmark").size(16, .semibold).frame(width: 44, height: 44).background(Paint.button, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close")
        }
    }
}

// MARK: - Weights

/// − weight +, or tap the number to type any weight.
struct WeightPicker: View {
    let exercise: Exercise
    @Binding var weight: Double
    var size: CGFloat = 46
    @State private var text = ""
    @State private var isEditing = false
    @FocusState private var hasKeyboard: Bool

    var body: some View {
        VStack(spacing: 2) {
            picker
            // The number keyboard has no key for this, and toolbars above it don't reliably show in sheets.
            if isEditing { TextLink("Done") { hasKeyboard = false } }
        }
    }

    private var picker: some View {
        PlusMinus(noun: "weight", change: { step in
            isEditing = false
            weight = max(Finding.lightest(exercise), weight + Double(step) * Finding.step(exercise))
        }) {
            if isEditing {
                TextField("Weight", text: $text)
                    .keyboardType(.decimalPad).multilineTextAlignment(.center).focused($hasKeyboard)
                    .size(size, .bold).monospacedDigit()
                    .onAppear { hasKeyboard = true }
                    .onChange(of: text) { if let typed = Exercise.typedWeight(text) { weight = typed } }
                    .onChange(of: hasKeyboard) { if !hasKeyboard { isEditing = false } }
            } else {
                Button {
                    text = weight == 0 ? "" : Exercise.number(weight)
                    isEditing = true
                } label: {
                    Text(weight == 0 && exercise.isBodyweight ? "Bodyweight" : exercise.shortLabel(weight))
                        .size(weight == 0 && exercise.isBodyweight ? 30 : size, .bold).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                        .frame(minWidth: 44, minHeight: 50)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(exercise.label(weight)). Type a weight")
            }
        }
    }
}

/// "185", "+15" or "bodyweight", for buttons.
private func inWords(_ exercise: Exercise, _ weight: Double) -> String {
    exercise.isBodyweight && weight == 0 ? "bodyweight" : exercise.shortLabel(weight)
}

private struct WeightSheet: View {
    @Environment(AppHost.self) private var host
    let slot: Slot
    let hurting: Hurting?
    @State private var weight: Double?

    var body: some View {
        if let state = host.phone.session?.state, let line = state[slot] {
            let exercise = line.exercise
            let hurt = hurting?.weight ?? line.weight
            let start = hurting == nil ? line.weight : min(line.weight, Finding.lighter(exercise, than: hurt))
            let new = weight ?? start
            SheetTitle("\(exercise.title) weight")
            WeightPicker(exercise: exercise, weight: Binding(get: { new }, set: { weight = $0 }))
            if let recommended = line.now.weight {
                Text("Recommended: \(exercise.label(recommended))").second().frame(maxWidth: .infinity)
            }
            if hurting != nil && new >= hurt {
                Text("Pick something lighter than \(exercise.label(hurt)).").foregroundStyle(Paint.warning)
            }
            Pad.big("Use \(inWords(exercise, new)) for \(sets(line))") {
                if let hurting {
                    host.phone.perform(.hurt(slot, exercise, hurting.place, .wentLighter, weight: hurt, set: hurting.set))
                }
                host.phone.perform(.changedWeight(slot, new))
                host.sheet = nil
            }
            .disabled(hurting != nil && new >= hurt)
        }
    }

    private func sets(_ line: WorkoutState.Line) -> String {
        guard let first = line.unresolved.first, let last = line.unresolved.last else { return "the bonus set" }
        return first == last ? "set \(first)" : "sets \(first) to \(last)"
    }
}

private struct OtherWeightSheet: View {
    @Environment(AppHost.self) private var host
    let question: MachineQuestion
    @State private var weight: Double?

    var body: some View {
        let new = weight ?? question.guess + 10
        SheetTitle("Next weight after \(Exercise.number(question.above))")
        WeightPicker(exercise: question.exercise, weight: Binding(get: { new }, set: { weight = $0 }))
        if new <= question.above { Text("It has to be more than \(Exercise.number(question.above)).").foregroundStyle(Paint.warning) }
        Pad.big("Save \(Exercise.number(new))") {
            host.sheet = nil
            host.answer(question, new)
        }
        .disabled(new <= question.above)
    }
}

// MARK: - Fixing a set

struct SetEditor: View {
    let exercise: Exercise
    @Binding var weight: Double
    @Binding var reps: Int
    @Binding var repsLeft: Int?

    var body: some View {
        Text("Weight").size(13, .semibold).second()
        WeightPicker(exercise: exercise, weight: $weight, size: 30)
        Text("Reps").size(13, .semibold).second()
        PlusMinus(noun: "reps", change: { reps = max(0, reps + $0) }) { Text("\(reps)").size(30, .bold).monospacedDigit() }
        Text("RIR").size(13, .semibold).second()
        Choices(options: (0...4).map { ($0, repsLeftLabel($0)) }, selected: repsLeft) { repsLeft = $0 }
    }
}

struct NoteField: View {
    @Binding var note: String
    @FocusState private var hasKeyboard: Bool

    var body: some View {
        HStack {
            Text("Note").size(16, .bold)
            Spacer()
            if hasKeyboard { TextLink("Done") { hasKeyboard = false }.padding(.vertical, -7) }
        }
        .frame(minHeight: 30)
        TextField("Optional", text: $note, axis: .vertical)
            .lineLimit(3...8)
            .focused($hasKeyboard)
            .padding(11)
            .background(.white, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(Color(hex: 0xb9bfca), lineWidth: 1.5) }
            .accessibilityLabel("Note")
    }
}

/// A finished or skipped set of the workout going on. Keeps what is typed whatever the timers do.
private struct SetSheet: View {
    @Environment(AppHost.self) private var host
    let ref: SetRef
    @State private var draft: Draft?

    private struct Draft {
        var weight: Double
        var reps: Int
        var repsLeft: Int?
        var note: String
    }

    var body: some View {
        if let state = host.phone.session?.state, let set = state.set(ref), let line = state[ref.slot] {
            let exercise = set.performance?.exercise ?? line.exercise
            SheetTitle("\(exercise.title), set \(ref.number)")
            let saved = Draft(weight: set.performance?.weight ?? 0, reps: set.performance?.reps ?? 0,
                              repsLeft: set.performance?.repsLeft, note: set.note)
            let now = Binding(get: { draft ?? saved }, set: {
                draft = $0
                host.typing = (state.id, ref, $0.note)
            })
            if let done = set.performance {
                SetEditor(exercise: exercise, weight: now.weight, reps: now.reps, repsLeft: now.repsLeft)
                NoteField(note: now.note)
                Pad("Save", look: .go) { save(now.wrappedValue, done, old: set.note) }
                let reports = line.pains.filter { $0.exercise == exercise && ($0.weight ?? 0) <= done.weight }
                if !reports.isEmpty { Text("You reported that this hurt.").second() }
                // The lower back can still start to hurt after something else did.
                if !reports.contains(where: { $0.place == .lowerBack }) {
                    Pad("It hurt") {
                        // What was changed here counts too.
                        save(now.wrappedValue, done, old: set.note)
                        host.sheet = .hurts(ref)
                    }
                }
            } else if let why = set.skipReason {
                Text("Skipped: \(why.label.lowercased())").second()
                if state.running != nil {
                    Text("To do it after all, finish your current set first.").second()
                } else {
                    Pad("Do this set after all") {
                        host.phone.perform(.unskipped([ref]))
                        host.sheet = nil
                    }
                }
                NoteField(note: now.note)
                Pad("Save", look: .go) { saveNote(now.wrappedValue.note, old: set.note) }
            }
            Color.clear.frame(height: 0).onDisappear { host.keepNote() }
        }
    }

    private func save(_ new: Draft, _ done: Performance, old note: String) {
        if new.weight != done.weight || new.reps != done.reps || new.repsLeft != done.repsLeft {
            host.phone.perform(.corrected(ref, weight: new.weight, reps: new.reps, repsLeft: new.repsLeft))
        }
        saveNote(new.note, old: note)
    }

    private func saveNote(_ note: String, old: String) {
        let note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        host.typing = nil
        if note != old { host.phone.perform(.noted(ref, note)) }
        host.sheet = nil
    }
}

// MARK: - Another exercise

private struct StationSheet: View {
    @Environment(AppHost.self) private var host
    let station: Station

    var body: some View {
        if let state = host.phone.session?.state {
            let isRunning = state.running != nil, planned = state.planned
            SheetTitle(title(station, state))
            if let warning = state.warning(ifStarting: station) {
                Text("⚠ Not ideal yet. \(warning.why)").size(14, .semibold).foregroundStyle(Paint.warning)
            }
            ForEach(station.slots, id: \.self) { slot in
                if let line = state[slot], let number = state.numbers(of: slot, in: station).first(where: { !line.isResolved($0) }) {
                    let name = station.isPair ? "\(line.exercise.inSentence) set \(number)" : station.isBonusSet ? "the bonus set" : "set \(number)"
                    let back = planned.flatMap { station.slots.contains($0.ref.slot) ? nil : state[$0.ref.slot]?.exercise.inSentence }
                    Pad(isRunning ? "This set is \(line.exercise.inSentence) set \(number)" : "Do \(name) now",
                        detail: isRunning ? (state.running?.start == nil ? nil : "Keeps the start time")
                            : back.map { "\(line.exercise.label(line.weight)). Then back to \($0)" }, look: .go) {
                        host.sheet = nil
                        if station.isBonusSet && !isRunning {
                            host.phone.perform(.startedBonus(station))
                            host.phone.perform(.ordered(state.order(doingFirst: station)))
                        } else {
                            host.phone.perform(isRunning ? .reassigned(SetRef(slot, number)) : .picked(slot))
                        }
                    }
                }
            }
            if !isRunning, !station.isBonus, let planned, !station.slots.contains(planned.ref.slot), let other = state[planned.ref.slot] {
                Pad("Do all of it now", detail: "\(other.exercise.title) \(other.exercise.isPlural ? "wait" : "waits") until it's finished") {
                    host.sheet = nil
                    host.phone.perform(.ordered(state.order(doingFirst: station)))
                }
            }
            if station.slots.contains(where: { !(state[$0]?.sets.isEmpty ?? true) }) {
                VStack(spacing: 0) { SetRows(station: station, state: state) }.padding(.horizontal, 14).cardBack()
            }
        }
    }
}

// MARK: - Something wrong?

private struct WrongSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        SheetTitle("What's going on?")
        Pad("It hurts") { host.sheet = .hurts(nil) }
        Pad("Equipment is busy") { host.sheet = .busy }
        Pad("Skip something") { host.sheet = .skip }
        Pad("I'm short on time") { host.sheet = .shortOnTime }
        Pad("End or cancel workout") { host.sheet = .end }
    }
}

/// Pain only ever affects this exercise. It never ends the workout, and nothing is recorded until the
/// second choice.
private struct HurtsSheet: View {
    @Environment(AppHost.self) private var host
    /// The finished set that hurt, if it was reported there.
    let ref: SetRef?
    @State private var place: Pain.Place?

    var body: some View {
        if let state = host.phone.session?.state, let slot = ref?.slot ?? state.current?.ref.slot, let line = state[slot] {
            let exercise = line.exercise
            SheetTitle("\(exercise.title) \(exercise.isPlural ? "hurt" : "hurts")")
            Text("Where?").size(16, .bold)
            Choices(options: [(Pain.Place.lowerBack, "Lower back"), (.elsewhere, "Somewhere else")], selected: place) { place = $0 }
            if let place {
                let loadsBack = exercise == .squat || exercise == .hipExtension
                let standsIn = exercise == .beltSquat || exercise == .hipThrust
                if place == .lowerBack && loadsBack {
                    backInstead(line, state)
                } else if place == .lowerBack && standsIn {
                    advice("Skip \(exercise.inSentence)s too", "Give your back the day off from both.")
                    Pad("Skip \(exercise.inSentence)s", look: .go) { hurt(line, .lowerBack, .stopped) }
                } else {
                    Text("What do you want to do?").size(16, .bold)
                    if !(exercise.isBodyweight && line.weight == 0) {
                        Pad("Go lighter", detail: "Then pick a weight") { host.sheet = .weight(line.slot, hurting: Hurting(place: place, weight: weight(line), set: ref?.number)) }
                    }
                    Pad("Use a shorter range", detail: "Same weight") {
                        hurt(line, place, .shorterRange)
                        host.say("Noted. Same weight, shorter range.")
                    }
                    if !line.switched, let replacement = line.plan.replacement {
                        Pad("Switch to \(replacement.exercise.inSentence)", detail: label(replacement)) { change(line, place) }
                    }
                    Pad("Stop \(exercise.inSentence) for today") { hurt(line, place, .stopped) }
                }
            }
        }
    }

    @ViewBuilder private func backInstead(_ line: WorkoutState.Line, _ state: WorkoutState) -> some View {
        let stop = line.exercise == .squat ? "Stop squatting today." : "Stop hip extensions today."
        if let replacement = line.plan.replacement {
            let name = replacement.exercise.inSentence + "s"
            advice("Do \(name) for now", "\(stop) If \(name) hurt too, skip them.")
            Pad("Switch to \(name)", detail: label(replacement), look: .go) { change(line, .lowerBack) }
            Pad("They hurt too, skip them") {
                host.sheet = nil
                host.phone.perform(.hurt(line.slot, line.exercise, .lowerBack, .switched, weight: weight(line), set: ref?.number))
                host.phone.perform(.hurt(line.slot, replacement.exercise, .lowerBack, .stopped, weight: replacement.weight))
            }
        } else {
            advice("Skip \(line.exercise.inSentence)s today", "\(stop) The replacement hurt before, so skip that too.")
            Pad("Skip \(line.exercise.inSentence)s", look: .go) { hurt(line, .lowerBack, .stopped) }
        }
    }

    private func label(_ plan: Prescription) -> String { plan.weight.map(plan.exercise.label) ?? "Find a weight" }

    private func advice(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).size(16, .bold)
            Text(detail)
        }
        .panel(Paint.card)
    }

    private func change(_ line: WorkoutState.Line, _ place: Pain.Place) {
        let new = line.plan.replacement?.exercise.inSentence ?? ""
        hurt(line, place, .switched)
        host.say("Switched to \(new)")
    }

    private func hurt(_ line: WorkoutState.Line, _ place: Pain.Place, _ response: PainResponse) {
        let weight = weight(line)
        host.sheet = nil
        host.phone.perform(.hurt(line.slot, line.exercise, place, response, weight: weight, set: ref?.number))
    }

    private func weight(_ line: WorkoutState.Line) -> Double {
        let state = host.phone.session?.state
        return ref.flatMap { state?.set($0)?.performance?.weight } ?? state?.weightThatHurts(line.slot) ?? line.weight
    }
}

/// For a finished set of an exercise that is over, so there is nothing left to decide today.
private struct HurtAfterwardsSheet: View {
    @Environment(AppHost.self) private var host
    let ref: SetRef
    @State private var place: Pain.Place?

    var body: some View {
        if let done = host.phone.session?.state.set(ref)?.performance {
            SheetTitle("\(done.exercise.title) hurt")
            Text("Where?").size(16, .bold)
            Choices(options: [(Pain.Place.lowerBack, "Lower back"), (.elsewhere, "Somewhere else")], selected: place) { place = $0 }
            Pad("Save", look: .go) {
                guard let place else { return }
                host.sheet = nil
                host.phone.perform(.hurt(ref.slot, done.exercise, place, .afterwards, weight: done.weight, set: ref.number))
                host.say("Noted. It counts for next time.")
            }
            .disabled(place == nil)
        }
    }
}

private struct BusySheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        if let state = host.phone.session?.state, let current = state.current, let line = state[current.ref.slot] {
            let others = state.order.filter { !state.isDone($0) && $0 != current.station && !$0.isBonus }
            SheetTitle(line.exercise == .chinUp ? "The chin-up bar is busy" : line.exercise.isPlural ? "The dumbbells are busy" : "\(line.exercise.title) is busy")
            if !others.isEmpty { Text("Do another one first").size(16, .bold) }
            ForEach(others) { station in
                let warning = state.warning(ifStarting: station)
                Pad(title(station, state), detail: warning.map { "⚠ \($0.why)" } ?? "Fine to swap") {
                    host.sheet = nil
                    if state.running != nil { host.phone.perform(.undidStart) }
                    host.phone.perform(.ordered(state.order(doingFirst: station)))
                }
            }
            if !line.switched, let replacement = line.plan.replacement {
                Text(others.isEmpty ? "Replace it" : "Or replace it").size(16, .bold)
                Pad(replacement.exercise.title, detail: replacement.weight.map(replacement.exercise.label) ?? "Find a weight") {
                    host.sheet = nil
                    host.phone.perform(.replaced(line.slot))
                }
            } else if others.isEmpty {
                Text("Nothing else is left to do first, and there's no replacement.")
                Pad("Skip it") { host.sheet = .skip }
            }
        }
    }
}

private struct SkipSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        if let state = host.phone.session?.state, let current = state.current, let line = state[current.ref.slot] {
            SheetTitle("Skip")
            Pad("Skip \(current.station.isPair ? line.exercise.inSentence + " " : "")set \(current.ref.number)") { host.sheet = .why(.one(current.ref)) }
            if !current.station.isBonusSet {
                Pad("Skip the rest of \(line.exercise.inSentence)") { host.sheet = .why(.rest(line.slot)) }
            }
            Text("You can undo either of these.").second()
        }
    }
}

/// One tap on a reason completes it.
private struct WhySheet: View {
    @Environment(AppHost.self) private var host
    let what: SkipWhat

    var body: some View {
        SheetTitle("Why?")
        ForEach(SkipReason.allCases, id: \.self) { reason in
            Pad(reason.label) { skip(reason) }
        }
        TextLink(what == .everything ? "Keep going" : "Don't skip") { host.sheet = nil }
    }

    private func skip(_ reason: SkipReason) {
        if reason == .itHurts {
            host.sheet = .hurts(nil)
            return
        }
        host.sheet = nil
        switch what {
        case .one(let ref): host.phone.perform(.skipped([ref], reason))
        case .rest(let slot):
            let refs = (host.phone.session?.state[slot]?.unresolved ?? []).map { SetRef(slot, $0) }
            host.phone.perform(.skipped(refs, reason))
        case .everything: host.phone.perform(.endedEarly(reason))
        }
    }
}

private struct ShortSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        let phone = host.phone, now = phone.now()
        let state = phone.session?.state ?? phone.preview, pace = Pace(phone.log.workouts)
        let cuts = state.cuts
        SheetTitle("Short on time")
        Text("Done about \(pace.finish(state, now: now).clock) now").second()
        ForEach(Array(cuts.enumerated()), id: \.offset) { index, cut in
            Pad(name(cut.cut, state), detail: "Saves about \(pace.minutesSaved(state, skipping: cut.sets, now: now)) min",
                look: index == 0 ? .go : .neutral) {
                host.sheet = nil
                if phone.session == nil { phone.cutToday(cut.cut) } else { phone.perform(.skipped(cut.sets, .shortOnTime)) }
            }
        }
        if cuts.isEmpty { Text("Nothing left that's worth cutting.") }
        Text("This doesn't hold back your weights.").second()
    }

    private func name(_ cut: Program.Cut, _ state: WorkoutState) -> String {
        switch cut {
        case .exercise(let slot):
            let name = Program.rules(for: slot).exercise.inSentence + "s"
            return state[slot]?.isStarted == true ? "Skip the rest of the \(name)" : "Skip \(name)"
        case .lastSet(let slot):
            let sets = Program.rules(for: slot).sets
            return "Skip the \(sets == 4 ? "4th" : "3rd") \(Program.rules(for: slot).exercise.inSentence) set"
        }
    }
}

private struct EndSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        if let state = host.phone.session?.state {
            let title = state.beginning.plan.letter.title
            SheetTitle("End or cancel workout")
            if state.isEmpty {
                Text("Nothing is logged yet, so there's nothing to save.")
            } else {
                Pad("End now and save", detail: state.doneCount == 0 ? "Keeps the pain you reported."
                    : "\(count(state.doneCount)) logged. The rest are marked as skipped.", look: .go) { host.sheet = .why(.everything) }
            }
            Pad("Cancel and delete it", detail: "\(title) stays next. Your weights don't change.") {
                if state.isEmpty {
                    host.sheet = nil
                    host.phone.perform(.deleted)
                    host.say("Workout canceled")
                } else {
                    host.sheet = .delete
                }
            }
            Pad("Keep going") { host.sheet = nil }
        }
    }
}

private struct DeleteSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        if let state = host.phone.session?.state {
            let pain = state.hasPain ? "the pain you reported" : nil
            let sets = state.doneCount > 0 ? count(state.doneCount) : nil
            SheetTitle("Delete this workout?")
            Text("\([sets, pain].compactMap { $0 }.joined(separator: " and ").capitalizedFirst) will be deleted. You can't undo this.")
            Pad("Delete workout", look: .delete) {
                host.sheet = nil
                host.phone.perform(.deleted)
                host.say("Workout deleted")
            }
            Pad("Go back") { host.sheet = state.phase == .ended ? nil : .end }
        }
    }
}

// MARK: - Before a workout

private struct DaysSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        SheetTitle("Different workout")
        ForEach(Letter.allCases, id: \.self) { letter in
            Pad(letter.title, detail: exercises(letter), look: letter == host.phone.letter ? .selected : .neutral) {
                host.phone.choose(letter)
                host.sheet = nil
            }
        }
    }
}

func exercises(_ letter: Letter) -> String {
    Program.slots(on: letter).filter { !$0.isBonus }.map(\.exercise.title).joined(separator: ", ")
}

private struct BackPainSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        SheetTitle("Report back pain")
        Text("When did it start?").size(16, .bold)
        Pad("Today") { host.reportBack(daysAgo: 0) }
        Pad("Yesterday") { host.reportBack(daysAgo: 1) }
        Pad("Earlier") { host.sheet = .backEarlier }
    }
}

/// Whether squats or hip extensions need a break depends on the day.
private struct BackEarlierSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        SheetTitle("Which day?")
        ForEach(2..<7) { ago in Pad((host.phone.today + -ago).medium) { host.reportBack(daysAgo: ago) } }
        Pad("A week ago or more") { host.reportBack(daysAgo: 7) }
    }
}

private struct BackAdviceSheet: View {
    @Environment(AppHost.self) private var host

    var body: some View {
        SheetTitle("Take it easy on your back")
        ForEach(host.phone.backBreaks.breaks.filter { host.newBreaks.contains($0.0) }, id: \.0) { exercise, until in
            let isSquat = exercise == .squat
            Text("**This started soon after \(isSquat ? "squats" : "hip extensions"),** so do \(isSquat ? "belt squats" : "hip thrusts") for at least four weeks, until \(until.short).")
        }
        Text("Until it settles, do belt squats instead of squats, and hip thrusts instead of hip extensions. If one of those hurts too, skip it.")
        Text("The Today tab asks about your back before each workout, until you've said No twice in a row.").second()
        Pad("OK", look: .go) { host.sheet = nil }
    }
}

// MARK: - After a workout

private struct LeftoverSheet: View {
    @Environment(AppHost.self) private var host
    let workout: UUID

    var body: some View {
        if let file = host.phone.log[workout] {
            SheetTitle("Questions from \(file.day.medium)")
            QuestionBoxes(questions: host.phone.log.questions(about: workout), file: file) { answer in
                switch answer {
                case .pain(let slot, let exercise, let felt): host.phone.edit(workout, slot) { $0.setLighterWeight(felt, for: exercise) }
                case .weight(let slot, let exercise, let choice): host.phone.edit(workout, slot) { $0.setAnswer(choice, for: exercise) }
                case .fourthSets(let skip): host.phone.answerFourthSets(workout, skip: skip)
                }
            }
            Pad("Done", look: .go) {
                host.phone.closeLeftover(workout)
                host.sheet = nil
            }
        }
    }
}

private struct NextTimeSheet: View {
    @Environment(AppHost.self) private var host
    let next: NextTime
    let workout: UUID
    @State private var weight: Double?

    var body: some View {
        let exercise = next.exercise
        SheetTitle("\(exercise.title): \(next.isPaused ? "paused" : next.weight.map(exercise.shortLabel) ?? "find it")")
        Text(next.reason)
        VStack(spacing: 8) {
            ForEach(recent, id: \.id) { workout in
                HStack {
                    Text(workout.day == host.phone.today ? "Today" : workout.day.medium)
                    Spacer()
                    Text(reps(workout)).second()
                }
                .padding(.horizontal, 12).frame(minHeight: 46).cardBack()
            }
        }
        if !next.isPaused {
            if let big = next.bigStep { Pad("Go to \(exercise.shortLabel(big)) anyway") { choose(big) } }
            if let old = next.upFrom { Pad("Stay at \(inWords(exercise, old))") { choose(old) } }
            Text("Or pick a weight").size(16, .bold)
            let new = weight ?? next.weight ?? Finding.lightest(exercise)
            WeightPicker(exercise: exercise, weight: Binding(get: { new }, set: { weight = $0 }), size: 30)
            Pad("Use \(inWords(exercise, new))", look: .go) { choose(new) }
        }
    }

    private func choose(_ weight: Double) {
        if weight != next.weight { host.phone.setWeight(weight, next.slot, next.exercise) }
        host.sheet = nil
    }

    private var recent: [WorkoutFile] {
        Array(host.phone.log.workouts.filter { $0[next.slot] != nil }.suffix(2).reversed())
    }

    private func reps(_ workout: WorkoutFile) -> String {
        let sets = workout[next.slot]?.sets.filter(\.isDone) ?? []
        guard let first = sets.first, let weight = first.weight else { return "Not done" }
        let name = first.exercise == next.exercise ? "" : first.exercise.title + ", "
        return "\(name)\(first.exercise.label(weight)): " + sets.map { "\($0.reps ?? 0)" }.joined(separator: ", ")
    }
}
