import ActivityKit

/// Compiled into the app, which starts the activity, and the widget extension,
/// which draws it. Kept out of `Shared` so the monitor extension, which has a
/// tight memory limit, never links ActivityKit.
struct UnlockActivityAttributes: ActivityAttributes {
    /// Empty: nothing about an unlock changes once it has been granted.
    struct ContentState: Codable, Hashable {}

    let countdown: UnlockCountdown
}
