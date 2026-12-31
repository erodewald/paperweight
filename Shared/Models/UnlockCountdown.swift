import Foundation

/// What the Lock Screen countdown shows for one timed unlock. Plain values, so
/// the widget target can compile it without FamilyControls.
struct UnlockCountdown: Codable, Hashable {
    /// When the token was tapped.
    let startedAt: Date
    /// When the unlock closes: exactly the expiry saved in the config.
    let expiresAt: Date
    /// When the phone next goes quiet. Usually `expiresAt`, but later when the
    /// unlock runs into open hours.
    let quietAt: Date

    /// Nil when there is nothing to count down to: the unlock is already over,
    /// or it closes into open time with no quiet ahead.
    init?(startedAt: Date, expiresAt: Date, resolver: ScheduleResolver) {
        guard startedAt < expiresAt else { return nil }
        if resolver.isFree(at: expiresAt) {
            guard let open = resolver.freeStatus(at: expiresAt) else { return nil }
            quietAt = open.ends
        } else {
            quietAt = expiresAt
        }
        self.startedAt = startedAt
        self.expiresAt = expiresAt
    }

    /// The range the system's own timer text and progress bar run over. They
    /// tick without the app and stop at zero.
    var interval: ClosedRange<Date> { startedAt...expiresAt }

    /// "OPEN", in the words the widgets use.
    func eyebrow(locale: Locale = .current) -> String {
        String(localized: "OPEN", bundle: L10n.bundle, locale: locale, comment: "Widget eyebrow, emphasis form")
    }

    /// "quiet at 3:15 PM". Worded as of the tap, because a Live Activity is
    /// drawn once and not redrawn as the clock moves.
    func quietLine(calendar: Calendar = .current, locale: Locale = .current) -> String {
        let short = WidgetState.dayClock(quietAt, from: startedAt, calendar: calendar, locale: locale, abbreviated: true)
        return String(localized: "quiet at \(short)", bundle: L10n.bundle, locale: locale, comment: "Lock Screen; keep under 24 characters")
    }
}
