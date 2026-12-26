import HealthKit
import SwiftUI
import WatchKit
import WorkoutCore

@main
struct LiftingWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup { WatchRoot().environment(WatchHost.shared) }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { WatchHost.shared.becameActive() }
            }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    func applicationDidFinishLaunching() { WatchHost.shared.open() }
    /// The phone started a workout and opened this app.
    func handle(_ workoutConfiguration: HKWorkoutConfiguration) { WatchHost.shared.phoneStartedWorkout() }
    /// The app was closed by the system in the middle of a workout.
    func handleActiveWorkoutRecovery() { WatchHost.shared.recorder.recover() }
}

/// Connects the Watch's model to the screens, the phone, the buzzes and Apple Health.
@MainActor @Observable
final class WatchHost {
    static let shared = WatchHost()

    let model: WatchModel
    let recorder = Recorder()
    /// Next was tapped on "Bench done", for the set that finished it.
    var dismissed: SetRef?
    /// "Fix last set" is open.
    var fix: Fix?
    /// The number being turned to for a machine's next weight.
    var nextWeight: Double?
    /// "Big jump. Stay at 110 for now.", for a few seconds after answering.
    private(set) var reply: String?

    struct Fix: Equatable { var ref: SetRef; var reps: Int; var repsLeft: Int? }

    @ObservationIgnored private var link: Link!
    @ObservationIgnored private var buzzTask: Task<Void, Never>?
    @ObservationIgnored let isDemo: Bool

    private init() {
        #if DEBUG
        if let demo = Demo.requested {
            isDemo = true
            model = demo.gym.watch
            demo.runOnWatch()
            return
        }
        #endif
        isDemo = false
        model = WatchModel(store: try! FileStore(URL.applicationSupportDirectory.appending(path: "Lifting")))
    }

    func open() {
        guard !isDemo else {
            #if DEBUG
            Demo.requested?.show(self)
            #endif
            return
        }
        model.changed = { [unowned self] in changed() }
        recorder.started = { [unowned self] in noteRecording() }
        link = Link(outgoing: { [unowned self] in model.message() }, incoming: { [unowned self] in model.receive($0) })
        link.open()
        changed()
    }

    func becameActive() {
        model.checkForForgottenWorkout()
        guard !isDemo else { return }
        link.send()
        changed()
    }

    func phoneStartedWorkout() {
        // The workout itself may arrive a moment later. Recording starts now, so buzzes work with the wrist down.
        expectingUntil = .now + 60
        model.expectWorkout()
        recorder.start(at: .now)
        link.send(again: true)
        Task {
            try? await Task.sleep(for: .seconds(61))
            changed()
        }
    }

    @ObservationIgnored private var expectingUntil = Date.distantPast

    /// Tells the phone that it doesn't have to save this workout in Apple Health too.
    private func noteRecording() {
        if recorder.isRecording, model.session?.state.isRecordedByWatch == false { model.perform(.recordingInHealth) }
    }

    private func changed() {
        let state = model.session?.state
        if let fix, state?.lastLogged != fix.ref { self.fix = nil }
        if fix != nil, case .running = state?.phase { fix = nil }
        if nextWeight != nil, model.verdict.machineQuestion == nil { nextWeight = nil }
        guard !isDemo else { return }
        link.send()
        if let state {
            recorder.start(at: state.beginning.time)
            noteRecording()
        } else if Date.now > expectingUntil || model.justFinished {
            recorder.finish(discard: !model.justFinished, at: model.lastFinish)
        }
        scheduleBuzzes()
    }

    // MARK: Buzzes

    private func scheduleBuzzes() {
        buzzTask?.cancel()
        guard let state = model.session?.state else { return }
        let buzzes = state.buzzes(after: model.now()), end = state.endsByItself
        buzzTask = Task {
            for buzz in buzzes {
                try? await Task.sleep(for: .seconds(max(0, buzz.at.timeIntervalSince(model.now()))))
                if Task.isCancelled { return }
                // Wakes the phone app, so that its pop-up changes at zero too.
                if buzz.kind == .restOver { link.send(again: true) }
                await play(buzz.kind)
            }
            // A forgotten workout ends by itself.
            if let end {
                try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSince(model.now())) + 1))
                if !Task.isCancelled { model.checkForForgottenWorkout() }
            }
        }
    }

    private func play(_ kind: Buzz.Kind) async {
        let device = WKInterfaceDevice.current()
        switch kind {
        case .almost: device.play(.click)
        case .restOver:
            // Twice, to be felt while reading.
            device.play(.notification)
            try? await Task.sleep(for: .milliseconds(700))
            if !Task.isCancelled { device.play(.notification) }
        case .restReminder, .logReminder: device.play(.notification)
        }
    }

    // MARK: Buttons

    /// For buttons that move the workout on: not right after a screen change.
    func move(_ action: () -> Void) {
        if model.allowsTap(isFixing: fix != nil) { action() }
    }

    func openFix() {
        guard let state = model.session?.state, let ref = state.lastLogged, let done = state.set(ref)?.performance else { return }
        fix = Fix(ref: ref, reps: done.reps, repsLeft: done.repsLeft)
        model.screenChanged()
    }

    func saveFix(repsLeft: Int) {
        guard let fix, let done = model.session?.state.set(fix.ref)?.performance else { return }
        self.fix = nil
        model.perform(.corrected(fix.ref, weight: done.weight, reps: fix.reps, repsLeft: repsLeft))
        model.screenChanged()
    }

    func next(_ ref: SetRef) {
        dismissed = ref
        fix = nil
        model.screenChanged()
    }

    func answer(_ question: MachineQuestion, _ weight: Double?) {
        nextWeight = nil
        model.perform(.answeredNextWeight(question.exercise, above: question.above, guess: question.guess, real: weight))
        guard weight != nil, let session = model.session else { return }
        reply = session.reply(to: question, now: model.now())
        model.screenChanged()
        Task {
            try? await Task.sleep(for: .seconds(4))
            closeReply()
        }
    }

    func closeReply() {
        guard reply != nil else { return }
        reply = nil
        model.screenChanged()
    }
}
