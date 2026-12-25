import ActivityKit
import Foundation
import WorkoutCore

/// Starts, updates and ends the timer in the Dynamic Island.
@MainActor
final class PopUpController {
    private var shown: PopUp?
    private var queue: Task<Void, Never>?

    /// One after another, so that a quick change can't be overtaken by the one before.
    private func then(_ step: @escaping @Sendable () async -> Void) {
        queue = Task { [queue] in
            await queue?.value
            await step()
        }
    }

    /// Waits until the pop-up shows the last change. The system may pause the app right after a button's work.
    func finish() async { await queue?.value }

    func update(_ popUp: PopUp?, workout: String, now: Date) {
        let isRunning = !Activity<PopUpAttributes>.activities.isEmpty
        guard let popUp else {
            shown = nil
            guard isRunning else { return }
            then { for activity in Activity<PopUpAttributes>.activities { await activity.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        if popUp == shown && isRunning { return }
        // Going stale is what changes the screen when rest is over, even if the app isn't running then.
        let end: Date? = switch popUp.mode {
        case .resting(_, let end, _): end
        case .fixing(let end): end
        default: nil
        }
        let content = ActivityContent(state: popUp, staleDate: end.map { max($0, now) })
        if isRunning {
            shown = popUp
            then { for activity in Activity<PopUpAttributes>.activities { await activity.update(content) } }
        } else if ActivityAuthorizationInfo().areActivitiesEnabled {
            // Only works while the app is open. If it fails, the next change tries again.
            if (try? Activity.request(attributes: PopUpAttributes(workout: workout), content: content)) != nil { shown = popUp }
        }
    }
}
