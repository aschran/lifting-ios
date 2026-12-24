import ActivityKit
import Foundation
import WorkoutCore

/// Starts, updates and ends the timer in the Dynamic Island.
@MainActor
final class PopUpController {
    private var shown: PopUp?

    func update(_ popUp: PopUp?, workout: String, now: Date) {
        let running = Activity<PopUpAttributes>.activities
        guard let popUp else {
            shown = nil
            for activity in running { Task { await activity.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        if popUp == shown && !running.isEmpty { return }
        // Going stale is what changes the screen when rest is over, even if the app isn't running then.
        let end: Date? = switch popUp.mode {
        case .resting(_, let end, _): end
        case .fixing(let end): end
        default: nil
        }
        let content = ActivityContent(state: popUp, staleDate: end.map { max($0, now) })
        if let activity = running.first {
            shown = popUp
            Task { await activity.update(content) }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            // Only works while the app is open. If it fails, the next change tries again.
            if (try? Activity.request(attributes: PopUpAttributes(workout: workout), content: content)) != nil { shown = popUp }
        }
    }
}
