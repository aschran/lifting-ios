import Foundation
import HealthKit
import WorkoutCore

/// Opens the Watch app, reads the average heart rate, and saves workouts the Watch didn't record.
@MainActor
final class PhoneHealth {
    private let store = HKHealthStore()
    private static let heartRate = HKQuantityType(.heartRate)

    static var configuration: HKWorkoutConfiguration {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .traditionalStrengthTraining
        configuration.locationType = .indoor
        return configuration
    }

    /// iOS doesn't say whether reading was allowed.
    func ask() async -> Bool {
        (try? await store.requestAuthorization(toShare: [HKObjectType.workoutType()],
                                               read: [Self.heartRate, HKObjectType.workoutType()])) != nil
    }

    var wasAsked: Bool { store.authorizationStatus(for: HKObjectType.workoutType()) != .notDetermined }

    func openWatchApp() {
        Task { try? await store.startWatchApp(toHandle: Self.configuration) }
    }

    func averageHeartRate(from start: Date, to end: Date) async -> Int? {
        let query = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: Self.heartRate, predicate: HKQuery.predicateForSamples(withStart: start, end: end)),
            options: .discreteAverage)
        let average = try? await query.result(for: store)?.averageQuantity()
        return average.map { Int($0.doubleValue(for: .count().unitDivided(by: .minute())).rounded()) }
    }

    func save(_ workout: WorkoutFile) {
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized, workout.doneCount > 0 else { return }
        let builder = HKWorkoutBuilder(healthStore: store, configuration: Self.configuration, device: .local())
        let start = workout.started.date, end = max(workout.ended.date, start.addingTimeInterval(1))
        Task {
            try? await builder.beginCollection(at: start)
            try? await builder.endCollection(at: end)
            _ = try? await builder.finishWorkout()
        }
    }
}
