import Foundation

@MainActor
final class MockUnlockCountdown: UnlockCountdownPresenting {
    private(set) var started: [UnlockCountdown] = []
    /// What the Lock Screen would show now.
    private(set) var showing: UnlockCountdown?

    func start(_ countdown: UnlockCountdown) {
        started.append(countdown)
        showing = countdown
    }

    func end() { showing = nil }
}
