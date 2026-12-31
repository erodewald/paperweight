import ActivityKit
import Foundation

/// Puts the timed-unlock countdown on the Lock Screen as a Live Activity.
///
/// The hard part is taking it down on time. The app is suspended soon after the
/// user leaves it, the monitor extension that re-applies the shield can't see
/// the app's activities, and there is no push server. So the activity is ended
/// the moment it starts, with a dismissal date at the unlock's expiry: iOS keeps
/// an ended activity on the Lock Screen, still ticking, and removes it at that
/// date by itself.
///
/// The cost is the Dynamic Island, which drops an activity as soon as it ends.
@MainActor
struct UnlockActivityPresenter: UnlockCountdownPresenting {
    private typealias UnlockActivity = Activity<UnlockActivityAttributes>

    func start(_ countdown: UnlockCountdown) {
        end()
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let content = ActivityContent(state: UnlockActivityAttributes.ContentState(),
                                      staleDate: countdown.expiresAt)
        do {
            let activity = try UnlockActivity.request(
                attributes: UnlockActivityAttributes(countdown: countdown), content: content)
            Task { await activity.end(content, dismissalPolicy: .after(countdown.expiresAt)) }
        } catch {
            // The countdown is a courtesy; the unlock stands without it.
            print("UnlockActivityPresenter: request failed: \(error)")
        }
    }

    func end() {
        // Read the list now, not inside the task: `start` calls this first, and
        // a list read later would include the activity it is about to add.
        // Activities that ended but are still on screen are in it too.
        let current = UnlockActivity.activities
        guard !current.isEmpty else { return }
        Task {
            for activity in current { await activity.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
