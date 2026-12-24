import Foundation
import HealthKit

/// Records the workout in Apple Health. While it runs, the app stays awake with the wrist down, which is
/// what makes the buzzes and the heart rate work.
@MainActor @Observable
final class Recorder: NSObject {
    private(set) var heartRate: Int?
    @ObservationIgnored private(set) var isRecording = false
    @ObservationIgnored var started: () -> Void = {}
    @ObservationIgnored private let store = HKHealthStore()
    @ObservationIgnored private var session: HKWorkoutSession?
    @ObservationIgnored private var builder: HKLiveWorkoutBuilder?
    @ObservationIgnored private var isStarting = false

    private static let configuration: HKWorkoutConfiguration = {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }()

    func start(at date: Date) { open(newAt: date) }

    /// After the system closed the app in the middle of a workout.
    func recover() { open(newAt: nil) }

    /// Goes on with a recording that is still running, or starts a new one.
    private func open(newAt date: Date?) {
        guard session == nil, !isStarting, HKHealthStore.isHealthDataAvailable() else { return }
        isStarting = true
        Task {
            defer { isStarting = false }
            if let old = try? await store.recoverActiveWorkoutSession() {
                follow(old)
                isRecording = true
                started()
                return
            }
            guard let date else { return }
            try? await store.requestAuthorization(
                toShare: [HKObjectType.workoutType()],
                read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKObjectType.workoutType()])
            guard let new = try? HKWorkoutSession(healthStore: store, configuration: Self.configuration) else { return }
            follow(new)
            new.startActivity(with: date)
            do {
                try await builder?.beginCollection(at: date)
                isRecording = true
                started()
            } catch {
                // Buzzes still work; the phone saves the workout instead.
            }
        }
    }

    private func follow(_ new: HKWorkoutSession) {
        session = new
        builder = new.associatedWorkoutBuilder()
        new.delegate = self
        builder?.delegate = self
        builder?.dataSource = HKLiveWorkoutDataSource(healthStore: store, workoutConfiguration: Self.configuration)
    }

    func finish(discard: Bool) {
        guard let session, let builder else { return }
        self.session = nil
        self.builder = nil
        heartRate = nil
        isRecording = false
        let end = Date.now
        session.end()
        Task {
            if discard {
                builder.discardWorkout()
            } else {
                try? await builder.endCollection(at: end)
                _ = try? await builder.finishWorkout()
            }
        }
    }

    fileprivate func show(_ rate: Int) { heartRate = rate }
}

extension Recorder: HKWorkoutSessionDelegate, HKLiveWorkoutBuilderDelegate {
    nonisolated func workoutSession(_ session: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {}
    nonisolated func workoutSession(_ session: HKWorkoutSession, didFailWithError error: any Error) {
        Task { @MainActor in
            // Lets the next change try again.
            self.session = nil
            self.builder = nil
            self.isRecording = false
        }
    }
    nonisolated func workoutBuilderDidCollectEvent(_ builder: HKLiveWorkoutBuilder) {}
    nonisolated func workoutBuilder(_ builder: HKLiveWorkoutBuilder, didCollectDataOf types: Set<HKSampleType>) {
        let type = HKQuantityType(.heartRate)
        guard types.contains(type), let latest = builder.statistics(for: type)?.mostRecentQuantity() else { return }
        let rate = Int(latest.doubleValue(for: .count().unitDivided(by: .minute())).rounded())
        Task { @MainActor in self.show(rate) }
    }
}
