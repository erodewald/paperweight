#if os(iOS)
import Foundation

/// Not compiled into the widget target, for the same reason as
/// `WidgetSnapshot+Config`: `PaperweightConfig` carries Family Controls types.
extension UnlockCountdown {
    /// The countdown for the unlock saved in `config`, or nil when none is
    /// running or Paperweight is off (then no quiet is coming back).
    init?(config: PaperweightConfig, now: Date = Date()) {
        guard config.isEnabled, let expiry = config.unlockExpiresAt else { return nil }
        self.init(startedAt: now, expiresAt: expiry, resolver: config.resolver)
    }
}
#endif
