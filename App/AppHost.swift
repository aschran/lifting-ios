import ActivityKit
import Foundation
import Network
import SwiftUI
import UIKit
import WorkoutCore

enum Tab: String, CaseIterable, Identifiable {
    case today = "Today", history = "History", progress = "Progress", settings = "Settings"
    var id: Self { self }
}

/// Connects the phone's model to the screens, the Watch, the pop-up, Apple Health and the internet.
@MainActor @Observable
final class AppHost {
    static let shared = AppHost()

    private(set) var phone: PhoneModel
    var tab = Tab.today {
        didSet { if tab != oldValue { sheet = nil } }
    }
    var sheet: Sheet?
    var historyDetail: UUID?
    /// A note being typed. If the workout ends meanwhile, it is saved.
    @ObservationIgnored var typing: (workout: UUID, ref: SetRef, note: String)?
    /// Four-week breaks that began with the last report of back pain.
    private(set) var newBreaks: [Exercise] = []
    /// A short message at the top that goes away by itself.
    private(set) var toast: String?

    @ObservationIgnored private var link: Link!
    @ObservationIgnored private let popUp = PopUpController()
    @ObservationIgnored let health = PhoneHealth()
    @ObservationIgnored let notifier = Notifier()
    @ObservationIgnored private let network = NWPathMonitor()
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var shownExercise: SetRef?
    /// Screens with made-up data, for screenshots and tests.
    @ObservationIgnored let isDemo: Bool

    private init() {
        #if DEBUG
        if let demo = Demo.requested {
            isDemo = true
            phone = demo.model
            demo.prepare(phone)
            tab = demo.tab
            return
        }
        #endif
        isDemo = false
        phone = Self.makePhone()
    }

    private static func makePhone() -> PhoneModel {
        // Without a folder nothing can be saved, so there is nothing sensible to show.
        let store = try! FileStore(URL.applicationSupportDirectory.appending(path: "Lifting"))
        return PhoneModel(store: store, keys: Keychain(), app: BuildInfo.label)
    }

    private func connectModel() {
        phone.changed = { [unowned self] in changed() }
        phone.workoutEnded = { [unowned self] workout, isRecorded in if !isRecorded { health.save(workout) } }
    }

    func open() {
        PopUpActions.perform = { [unowned self] in
            act($0)
            await popUp.finish()
        }
        connectModel()
        #if DEBUG
        if isDemo {
            Demo.requested?.show(self)
            return
        }
        #endif
        link = Link(outgoing: { [unowned self] in phone.message() }, incoming: { [unowned self] in
            // Enough time to save, answer and update the pop-up when woken in the background.
            keepAwake(for: 2)
            phone.receive($0)
            // The Watch also sends when a rest is over, with nothing new in it.
            popUp.update(phone.popUp, workout: workoutTitle, now: phone.now())
        })
        link.reachabilityChanged = { [unowned self] in updateNotifications() }
        link.open()
        network.pathUpdateHandler = { path in
            guard path.status == .satisfied else { return }
            Task { @MainActor in await AppHost.shared.phone.upload() }
        }
        network.start(queue: .main)
        popUp.update(phone.popUp, workout: workoutTitle, now: phone.now())
    }

    func becameActive() {
        if phone.isBlocked {
            // It was opened in the background before the phone was unlocked.
            phone = Self.makePhone()
            connectModel()
        }
        phone.checkForForgottenWorkout()
        guard !isDemo else {
            showDemoPopUp()
            return
        }
        link.send()
        popUp.update(phone.popUp, workout: workoutTitle, now: phone.now())
        notifier.schedulePhotos(phone.memory.isSetUp && phone.memory.photoReminder ? phone.memory.photosDue : nil)
        Task { await phone.upload() }
        timer?.cancel()
        timer = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                phone.checkForForgottenWorkout()
            }
        }
    }

    /// The real pop-up with a made-up workout, for a test that holds it open.
    private func showDemoPopUp() {
        #if DEBUG
        guard Demo.requested?.name.hasPrefix("island") == true else { return }
        popUp.update(phone.popUp, workout: workoutTitle, now: phone.now())
        updatePopUpLater()
        #endif
    }

    private var workoutTitle: String { phone.session?.state.beginning.plan.letter.title ?? "" }

    private func changed() {
        closeOutdatedSheet()
        guard !isDemo else {
            showDemoPopUp()
            return
        }
        link.send()
        popUp.update(phone.popUp, workout: workoutTitle, now: phone.now())
        updateNotifications()
        updatePopUpLater()
        if phone.session == nil && phone.waiting > 0 {
            keepAwake(for: 25)
            Task { await phone.upload() }
        }
    }

    private var currentRest: WorkoutState.Rest? {
        if case .rest(let rest) = phone.session?.state.phase { rest } else { nil }
    }

    // MARK: Pop-up

    private func act(_ action: PopUpAction) {
        guard phone.allowsTapInPopUp() || { if case .changeReps = action { true } else { false } }() else { return }
        // Until the pop-up shows it.
        keepAwake(for: 2)
        switch action {
        case .start: phone.startSet(timed: true)
        case .alreadyDid: phone.startSet(timed: false)
        case .fix: phone.startFixInPopUp()
        case .changeReps(let step): phone.changePopUpReps(by: step)
        case .repsLeft(let left):
            if phone.popUpFix != nil { phone.fixInPopUp(repsLeft: left) } else { phone.log(repsLeft: left) }
        }
    }

    @ObservationIgnored private var popUpTask: Task<Void, Never>?

    /// Lights up Start after 15 seconds, and turns the clock around at zero. In the background, the app can only stay
    /// awake for the first one. For the second one, the Watch wakes it.
    private func updatePopUpLater() {
        popUpTask?.cancel()
        guard let rest = currentRest else { return }
        if rest.isLocked(at: phone.now()) { keepAwake(for: rest.lockedUntil.timeIntervalSince(phone.now()) + 1) }
        popUpTask = Task {
            for date in [rest.lockedUntil, rest.end] where date > phone.now() {
                try? await Task.sleep(for: .seconds(date.timeIntervalSince(phone.now()) + 0.05))
                if Task.isCancelled { return }
                popUp.update(phone.popUp, workout: workoutTitle, now: phone.now())
            }
        }
    }

    /// Asks the system for a little time in the background. It allows about 30 seconds.
    private func keepAwake(for seconds: TimeInterval) {
        let time = BackgroundTime()
        time.id = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { time.end() } }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            time.end()
        }
    }

    /// Has to be given back exactly once, also when the system wants it back early.
    @MainActor
    private final class BackgroundTime {
        var id = UIBackgroundTaskIdentifier.invalid

        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }

    private func updateNotifications() {
        // The Watch buzzes, so the phone only speaks up without it.
        notifier.scheduleRest(link.isReachable ? nil : currentRest, title: phone.popUp?.title ?? "", now: phone.now())
    }

    // MARK: Screens

    /// A sheet about the exercise that was on screen makes no sense for the next one. Notes stay open.
    private func closeOutdatedSheet() {
        let current = phone.session?.state.current?.ref
        defer { shownExercise = current }
        guard let sheet else { return }
        if phone.session == nil && sheet.needsWorkout {
            saveTyping()
            self.sheet = nil
        }
        if sheet.isAboutCurrentExercise && current?.slot != shownExercise?.slot { self.sheet = nil }
    }

    /// A sheet swiped away keeps its note.
    func keepNote() {
        guard let typing, let state = phone.session?.state, state.id == typing.workout, let set = state.set(typing.ref) else { return }
        self.typing = nil
        let note = typing.note.trimmingCharacters(in: .whitespacesAndNewlines)
        if note != set.note { phone.perform(.noted(typing.ref, note)) }
    }

    private func saveTyping() {
        guard let typing else { return }
        self.typing = nil
        let note = typing.note.trimmingCharacters(in: .whitespacesAndNewlines)
        phone.edit(typing.workout, typing.ref.slot) { record in
            guard let index = record.sets.firstIndex(where: { $0.number == typing.ref.number }) else { return }
            record.sets[index].note = note.isEmpty ? nil : note
        }
    }

    func reportBack(daysAgo: Int) {
        let before = phone.backBreaks.breaks
        phone.reportBackPain(daysAgo: daysAgo)
        newBreaks = phone.backBreaks.breaks.filter { new in !before.contains { $0 == new } }.map(\.0)
        sheet = .backAdvice
    }

    /// Permissions that were skipped at first launch are asked for with the first workout.
    func openWatchAndAsk() {
        Task {
            if !health.wasAsked { _ = await health.ask() }
            health.openWatchApp()
            if await notifier.status() == .notDetermined { _ = await notifier.ask() }
        }
    }

    func say(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { toast = nil }
        }
    }

    /// For buttons that move the workout on.
    func move(_ action: () -> Void) {
        if phone.allowsTap() { action() }
    }

    /// To the workout, from another tab or the pop-up.
    func showWorkout() {
        tab = .today
        historyDetail = nil
    }
}
