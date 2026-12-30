#if os(iOS)
import SwiftUI
import FamilyControls

@MainActor
final class HomeViewModel: ObservableObject {
    @Published var config: PaperweightConfig
    @Published var error: Error?

    /// Session memory of which planned days a removal truncated to "ends
    /// tonight" rather than deleting outright, so the list screen can explain
    /// why a row still shows. Not persisted: the model can't tell a truncated
    /// range apart from one that was always meant to end today, and by
    /// tomorrow the exception is pruned anyway.
    @Published private(set) var truncatedDayExceptionIDs: Set<UUID> = []

    private let configStore: ConfigStore
    private let familyService: FamilyControlsServiceProtocol
    private let restrictionService: RestrictionService
    private let widgetStore: WidgetSnapshotStore
    private let countdown: UnlockCountdownPresenting?

    init(
        configStore: ConfigStore = ConfigStore(),
        familyService: FamilyControlsServiceProtocol,
        restrictionService: RestrictionService = RestrictionService(),
        widgetStore: WidgetSnapshotStore = WidgetSnapshotStore(),
        countdown: UnlockCountdownPresenting? = nil
    ) {
        self.configStore = configStore
        self.familyService = familyService
        self.restrictionService = restrictionService
        self.widgetStore = widgetStore
        self.countdown = countdown
        self.config = configStore.load()
        enforceCoolOffExpiry()
        publishWidgetSnapshot()
    }

    func setEnabled(_ enabled: Bool) async {
        do {
            if enabled && !familyService.isAuthorized {
                try await familyService.requestAuthorization()
            }
            config.isEnabled = enabled
            // A fresh activation clears any pending tokenless-unlock request.
            if enabled { config.unlockRequestedAt = nil }
            try configStore.save(config)
            syncRestrictions()
        } catch {
            self.error = error
        }
    }

    func disablePaperweight() async throws {
        config.isEnabled = false
        config.unlockRequestedAt = nil
        config.unlockExpiresAt = nil
        try configStore.save(config)
        restrictionService.removeAll()
        countdown?.end()
        publishWidgetSnapshot()
    }

    /// Redeems a one-time recovery code: marks it permanently used and disables
    /// Paperweight, persisting both together so the code can never be reused.
    func disableWithRecoveryCode(_ codeID: UUID) {
        if let idx = config.recoveryCodes.firstIndex(where: { $0.id == codeID }) {
            config.recoveryCodes[idx].isUsed = true
        }
        config.isEnabled = false
        config.unlockRequestedAt = nil
        config.unlockExpiresAt = nil
        try? configStore.save(config)
        restrictionService.removeAll()
        countdown?.end()
        publishWidgetSnapshot()
    }

    func saveSelection() {
        try? configStore.save(config)
        syncRestrictions()
    }

    /// Saves a schedule edit. While armed this defers loosening to tomorrow;
    /// while off it simply replaces the schedule, since there is no lock to slip.
    func saveScheduleEdit(_ edit: PaperweightSchedule) {
        // Promote first. If the app has sat open past midnight with a change
        // still pending, applying a new edit against the stale active schedule
        // would overwrite that pending change — silently discarding a loosening
        // the user already waited a day for.
        config.promotePendingScheduleIfDue()
        if config.isEnabled {
            config.applyScheduleEdit(edit)
        } else {
            config.schedule = edit.isEmpty ? nil : edit
            config.pendingSchedule = nil
            config.pendingScheduleEffectiveAt = nil
        }
        try? configStore.save(config)
        syncRestrictions()
    }

    /// Persists a change that cannot affect what is restricted or anything the
    /// widget shows — unlike `saveSelection()`, this deliberately does not
    /// resync the shield or republish the widget snapshot.
    func saveConfig() {
        try? configStore.save(config)
    }

    /// True when there's at least one way to unlock — a registered NFC token or
    /// unused recovery codes. Paperweight must not be armed without one, or the
    /// only way back would be the cool-off / deleting the app.
    var hasUnlockMethod: Bool {
        config.registeredNFCTagUID != nil || config.recoveryCodes.contains { !$0.isUsed }
    }

    /// True when at least one app, category, or web domain is selected. Arming
    /// with nothing selected would shield nothing — "active" but useless.
    var hasAppsSelected: Bool {
        let s = config.selection
        return !(s.applicationTokens.isEmpty && s.categoryTokens.isEmpty && s.webDomainTokens.isEmpty)
    }

    // MARK: Cool-off unlock (tokenless)

    /// Whether a tokenless unlock is currently counting down.
    var isCoolOffPending: Bool { config.unlockRequestedAt != nil }

    /// Starts the cool-off countdown; Paperweight keeps enforcing until it
    /// elapses, then disables automatically.
    func requestCoolOffUnlock() {
        guard config.unlockRequestedAt == nil else { return }
        config.unlockRequestedAt = Date()
        try? configStore.save(config)
        publishWidgetSnapshot()
    }

    /// Cancels a pending cool-off unlock (e.g. the token turned up).
    func cancelCoolOffUnlock() {
        config.unlockRequestedAt = nil
        try? configStore.save(config)
        publishWidgetSnapshot()
    }

    /// Reloads the persisted config and brings the shield in line with it.
    ///
    /// Call this on foreground rather than `syncRestrictions()` alone. The
    /// unlock service (its own instance per screen) and the monitor extension
    /// write to the same persisted config through their own stores, so the
    /// in-memory copy here can be stale: a timed unlock granted on the unlock
    /// screen is not in `config` until it is read back. Syncing from the stale
    /// copy would re-shield a live unlock and drop its DeviceActivity expiry.
    func refresh() {
        config = configStore.load()
        syncRestrictions()
    }

    /// Brings the shield in line with the current config: lifted when disabled,
    /// mid-unlock, or inside a free window; applied otherwise. Safe to call any
    /// time.
    func syncRestrictions() {
        config.promotePendingScheduleIfDue()
        enforceCoolOffExpiry()
        enforceUnlockExpiry()
        defer { publishWidgetSnapshot() }
        if !config.isEnabled || !config.isUnlocked() { countdown?.end() }
        guard config.isEnabled, !config.isUnlocked() else {
            restrictionService.removeAll()
            return
        }
        if config.resolver.isFree(at: Date()) {
            restrictionService.removeAll()
        } else {
            restrictionService.apply(selection: config.selection, overrides: config.appOverrides)
        }
    }

    /// Adds a planned day under the deferral rule (see `PaperweightConfig.addDayException`),
    /// then persists and re-evaluates the shield. Throws `PaperweightConfig.ExceptionError`.
    func addDayException(_ exception: DayException) throws {
        try config.addDayException(exception)
        try configStore.save(config)
        syncRestrictions()
    }

    /// Removes a planned day; a quiet day that is today ends tonight instead.
    @discardableResult
    func removeDayException(id: UUID) -> PaperweightConfig.ExceptionRemoval {
        let result = config.removeDayException(id: id)
        if result == .truncatedToToday { truncatedDayExceptionIDs.insert(id) }
        try? configStore.save(config)
        syncRestrictions()
        return result
    }

    /// Edits a planned day as one validated change (see `PaperweightConfig.replaceDayException`).
    func replaceDayException(id: UUID, with edited: DayException) throws {
        try config.replaceDayException(id: id, with: edited)
        try configStore.save(config)
        syncRestrictions()
    }

    /// If a requested cool-off unlock has elapsed, disable Paperweight.
    private func enforceCoolOffExpiry() {
        guard config.isEnabled, let release = config.coolOffReleaseDate else { return }
        if Date() >= release {
            config.isEnabled = false
            config.unlockRequestedAt = nil
            try? configStore.save(config)
            restrictionService.removeAll()
        }
    }

    /// Clears a timed unlock whose window has closed, so a stale expiry can't
    /// keep the shield lifted after the app was killed mid-unlock.
    private func enforceUnlockExpiry() {
        guard let expiry = config.unlockExpiresAt, Date() >= expiry else { return }
        config.unlockExpiresAt = nil
        try? configStore.save(config)
    }

    /// Republishes the widget's view of the world. Called after every state
    /// change; the store itself no-ops when nothing visible actually changed.
    func publishWidgetSnapshot() {
        widgetStore.write(config: config, isScreenTimeAuthorized: familyService.isAuthorized)
    }
}
#endif
