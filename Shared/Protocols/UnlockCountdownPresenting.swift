import Foundation

/// Shows and clears the Lock Screen countdown for a timed unlock. The app
/// supplies the ActivityKit version; tests supply a mock. Nothing here can
/// change the unlock itself: the countdown only ever reports an expiry that has
/// already been saved.
@MainActor
protocol UnlockCountdownPresenting {
    /// Shows `countdown`, replacing any countdown already on screen.
    func start(_ countdown: UnlockCountdown)
    /// Clears any countdown on screen. Safe to call when there is none.
    func end()
}
