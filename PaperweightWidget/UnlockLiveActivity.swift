import ActivityKit
import SwiftUI
import WidgetKit

/// The timed unlock's countdown. Read-only like the widgets: no control on it
/// can extend or repeat the unlock.
///
/// Every moving part is a system timer view, so it stays accurate while the app
/// is suspended.
struct UnlockLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: UnlockActivityAttributes.self) { context in
            UnlockLockScreenView(countdown: context.attributes.countdown)
                .activityBackgroundTint(PW.black)
                .activitySystemActionForegroundColor(PW.clay)
                .widgetURL(WidgetState.home)
        } dynamicIsland: { context in
            // ActivityKit requires these. Today they show only for the instant
            // before the activity is ended; see `UnlockActivityPresenter`.
            let countdown = context.attributes.countdown
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    GlyphOrb(size: 40, systemName: "lock.open", tint: PW.clay)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    UnlockTimerText(countdown: countdown, size: 24)
                        .frame(maxWidth: 96)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(countdown.quietLine())
                        .font(.grotesk(13))
                        .foregroundStyle(PW.textMuted)
                }
            } compactLeading: {
                Image(systemName: "lock.open").foregroundStyle(PW.clay)
            } compactTrailing: {
                UnlockTimerText(countdown: countdown, size: 13)
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "lock.open").foregroundStyle(PW.clay)
            }
            .widgetURL(WidgetState.home)
            .keylineTint(PW.clay)
        }
    }
}

private extension WidgetState {
    static var home: URL? { URL(string: "paperweight://home") }
}

/// Counts down to the expiry and stops at zero.
struct UnlockTimerText: View {
    let countdown: UnlockCountdown
    let size: CGFloat

    var body: some View {
        Text(timerInterval: countdown.interval,
             countsDown: true,
             showsHours: countdown.expiresAt.timeIntervalSince(countdown.startedAt) >= 3600)
            .font(.grotesk(size, weight: .bold))
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(PW.clay)
    }
}

struct UnlockLockScreenView: View {
    /// True in StandBy, where the activity fills the display.
    @Environment(\.isActivityFullscreen) private var isFullscreen
    let countdown: UnlockCountdown

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                GlyphOrb(size: isFullscreen ? 56 : 44, systemName: "lock.open", tint: PW.clay)

                VStack(alignment: .leading, spacing: 3) {
                    Text(countdown.eyebrow())
                        .font(.grotesk(isFullscreen ? 12 : 10, weight: .semibold))
                        .tracking(1.6)
                        .foregroundStyle(PW.textFaint)
                    Text(countdown.quietLine())
                        .font(.grotesk(isFullscreen ? 17 : 14))
                        .foregroundStyle(PW.textPrimary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }

                Spacer(minLength: 8)

                UnlockTimerText(countdown: countdown, size: isFullscreen ? 42 : 30)
                    .frame(maxWidth: isFullscreen ? 160 : 116, alignment: .trailing)
            }

            ProgressView(timerInterval: countdown.interval, countsDown: true) {
                EmptyView()
            } currentValueLabel: {
                EmptyView()
            }
            .tint(PW.clay)
        }
        .padding(16)
    }
}
