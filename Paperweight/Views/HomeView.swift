import SwiftUI
import FamilyControls
import UIKit

struct HomeView: View {
    @StateObject private var vm = HomeViewModel(
        configStore: ConfigStore(),
        familyService: FamilyControlsService(),
        restrictionService: RestrictionService(),
        countdown: UnlockActivityPresenter()
    )
    @ObservedObject private var shortcutManager = ShortcutManager.shared
    #if DEBUG
    @ObservedObject private var debug = DebugSettings.shared
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showingPicker = false
    @State private var showingDisableSheet = false
    @State private var showNeedsUnlock = false
    @State private var showUnlockSetup = false
    @State private var showNeedsApps = false
    @State private var showingSchedule = false
    /// Pushes the planned-days list; `plannedDayRequest` names the row it
    /// pulses, set by the Home callout row or a widget deep link.
    @State private var showingPlannedDays = false
    @State private var plannedDayRequest: PlannedDayRequest?
    /// A widget link that arrived under a sheet, opened once the sheet closes.
    @State private var heldPlannedDay: PlannedDayRequest?
    /// Selection captured when the picker opens, to detect (and gate) removals.
    @State private var selectionSnapshot: FamilyActivitySelection?
    @State private var selectionRevertMessage: String?
    /// Fixed origin for the scene clock, so sway and blink phases are stable
    /// across redraws rather than restarting whenever the body re-evaluates.
    @State private var sceneEpoch = Date()
    /// When the current quiet window began, or `.distantPast` when it was already
    /// underway as Home appeared — which is what keeps the sprout from replaying
    /// on every launch.
    @State private var quietSince: Date?

    /// Quiet: armed and restricting right now (a scheduled blocked period, or
    /// always-blocked when no schedule is set).
    private var isQuiet: Bool {
        #if DEBUG
        // Presentation only — this shows the quiet screen without restricting
        // anything, so the artwork can be looked at during development.
        if debug.forceQuiet { return true }
        #endif
        guard vm.config.isEnabled else { return false }
        return !vm.config.resolver.isFree(at: Date())
    }

    /// The planned day deciding the schedule right now, while armed. It is the
    /// one thing the weekly grid on the Schedule screen cannot show, so Home
    /// names it wherever the lock (or the day off) came from it.
    private var plannedDayNow: DayException? {
        guard vm.config.isEnabled else { return nil }
        return vm.config.resolver.exception(on: .today())
    }

    var body: some View {
        NavigationStack {
            Group {
                // isQuiet is checked first so the #if DEBUG override inside it can
                // reach the locked screen. This is equivalent in Release: isQuiet
                // already guards on isEnabled, so not-armed still falls through to
                // setupState, armed-and-quiet still gives lockedState, and
                // armed-and-open still gives openState.
                if isQuiet {
                    lockedState
                } else if !vm.config.isEnabled {
                    setupState
                } else {
                    openState
                }
            }
            .pwScreen()
            .navigationTitle(Text(verbatim: ""))
            // The root never swaps, so pushing/popping the schedule stays clean —
            // keep this on the Group, not inside the branches, since setupState,
            // lockedState, and openState swap out from under it as config changes.
            .navigationDestination(isPresented: $showingSchedule) { ScheduleView(vm: vm) }
            .navigationDestination(isPresented: $showingPlannedDays) {
                DayExceptionsView(vm: vm, request: $plannedDayRequest)
            }
            .onAppear {
                // Already quiet at launch: start fully grown rather than replaying
                // the sprout, which would read as though the lock just happened.
                quietSince = isQuiet ? .distantPast : nil
            }
            .onChange(of: isQuiet) { _, quiet in
                quietSince = quiet ? Date() : nil
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink {
                        SettingsView(vm: vm,
                                     showingPicker: $showingPicker,
                                     onTurnOff: { showingDisableSheet = true })
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 17))
                            .foregroundStyle(PW.textMuted)
                    }
                }
            }
        }
        .tint(PW.sage)
        .familyActivityPicker(
            headerText: String(localized: "Choose apps and categories to make quiet.", bundle: L10n.bundle),
            footerText: String(localized: "Do not select Paperweight itself — quieting it could lock you out of these controls.", bundle: L10n.bundle),
            isPresented: $showingPicker,
            selection: $vm.config.selection)
        .onChange(of: showingPicker) { _, isPresented in
            if isPresented {
                selectionSnapshot = vm.config.selection
            } else {
                commitSelectionChange()
            }
        }
        .onChange(of: vm.config.isEnabled) { _, isEnabled in
            updateShortcutItems(isEnabled: isEnabled)
        }
        .onAppear {
            handlePendingShortcut()
            updateShortcutItems(isEnabled: vm.config.isEnabled)
        }
        .onChange(of: shortcutManager.pendingShortcutType) { _, _ in handlePendingShortcut() }
        .onOpenURL { url in handleWidgetLink(url) }
        .onChange(of: isCovered) { _, covered in
            guard !covered, let held = heldPlannedDay else { return }
            heldPlannedDay = nil
            openPlannedDay(held)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                vm.refresh()
                ScheduleService.shared.sync(config: vm.config)
            }
        }
        .sheet(isPresented: $showingDisableSheet) {
            DisablePaperweightSheet(vm: vm)
        }
        .alert("Error", isPresented: Binding(
            get: { vm.error != nil }, set: { if !$0 { vm.error = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(vm.error?.localizedDescription ?? "") }
        .alert("Change reverted", isPresented: Binding(
            get: { selectionRevertMessage != nil }, set: { if !$0 { selectionRevertMessage = nil } }
        )) { Button("OK", role: .cancel) {} } message: { Text(selectionRevertMessage ?? "") }
        .alert("Choose apps to quiet first", isPresented: $showNeedsApps) {
            Button("Choose Apps") { showingPicker = true }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Paperweight has nothing to quiet yet. Pick the apps or categories to make quiet first.")
        }
        .alert("Set up a way back first", isPresented: $showNeedsUnlock) {
            Button("Set It Up") { showUnlockSetup = true }
            Button("Not now", role: .cancel) {}
        } message: {
            Text("Before Paperweight can turn on, register an NFC token or generate recovery codes so you can always unlock.")
        }
        .sheet(isPresented: $showUnlockSetup) {
            NavigationStack { NFCSetupView(vm: vm) }
                .tint(PW.sage)
                .presentationDragIndicator(.visible)
        }
    }

    /// One side margin for all three states, so the banner doesn't shift when
    /// Home changes state.
    private static let margin: CGFloat = 20

    // MARK: - Locked (screen 01)

    private var lockedState: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let status = vm.config.resolver.quietStatus(at: context.date)
            VStack(alignment: .leading, spacing: 0) {
                banner(
                    eyebrow: String(localized: "● Locked", bundle: L10n.bundle, comment: "Banner eyebrow; keep the dot"),
                    eyebrowColor: PW.dawnGlow,
                    headline: status.map {
                        String(localized: "Down until \(WidgetState.dayClock($0.ends, from: context.date))", bundle: L10n.bundle,
                               comment: "A time (maybe with a day) follows")
                    } ?? String(localized: "Down until you say otherwise", bundle: L10n.bundle),
                    borderColor: PW.dawnGlow.opacity(0.4),
                    glow: true)

                if let planned = plannedDayNow {
                    plannedDayRow(planned)
                        .padding(.top, 12)
                }

                if let status {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(HomeCopy.countdown(status.remaining))
                            .font(.grotesk(44, weight: .bold))
                            .foregroundStyle(PW.textPrimary)
                        Text("left", comment: "Unit after the countdown: '2:14 left'")
                            .font(.grotesk(14, weight: .medium))
                            .foregroundStyle(PW.textMuted)
                    }
                    .padding(.top, 22)

                    progressBar(elapsed: 1 - status.remainingFraction)
                        .padding(.top, 10)

                    Text("Unlocks at \(WidgetState.dayClock(status.ends, from: context.date))")
                        .font(.grotesk(13))
                        .foregroundStyle(PW.textMuted)
                        .padding(.top, 6)
                }

                quietScene
                    .frame(maxHeight: .infinity)

                AccentButton(title: String(localized: "View schedule", bundle: L10n.bundle)) { showingSchedule = true }
                    .padding(.top, 8)

                Text("Emergency unlock lives in Settings — never here.")
                    .font(.grotesk(13))
                    .foregroundStyle(PW.textLabel)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 12)
            }
            .padding(.horizontal, Self.margin)
            .padding(.bottom, 24)
        }
    }

    /// How long the sprout takes once a quiet window begins.
    private static let sproutDuration: Double = 1.6

    /// Whether the chosen scene has anything that moves. Simple is static type,
    /// so it must not hold a 30fps clock open for no reason.
    private var sceneAnimates: Bool {
        vm.config.quietTheme != .simple && !reduceMotion
    }

    /// The chosen artwork, driven by one clock.
    ///
    /// `lock` is derived from the timeline's own date rather than an animated
    /// `@State`: a `Canvas` draw closure is not `Animatable`, so `withAnimation`
    /// on a stored `Double` would never interpolate it. Computing it per frame is
    /// what actually makes the scene grow in.
    ///
    /// Pausing rather than branching means a backgrounded app stops redrawing but
    /// keeps its last frame, so sway and blink don't snap when it returns.
    private var quietScene: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: scenePhase != .active || !sceneAnimates)) { context in
            let elapsed = quietSince.map { context.date.timeIntervalSince($0) } ?? 0
            scene(lock: PWMotion.settle(PWMotion.ramp(elapsed, 0, Self.sproutDuration)),
                  time: context.date.timeIntervalSince(sceneEpoch))
        }
    }

    @ViewBuilder
    private func scene(lock: Double, time: Double) -> some View {
        switch vm.config.quietTheme {
        case .simple:    SimpleScene(lock: lock)
        case .diorama:   bleed(DioramaScene(lock: lock, time: time))
        case .overgrown: bleed(OvergrownScene(lock: lock, time: time))
        }
    }

    /// Runs the artwork out to the screen edges and fades its foot. Held to the
    /// text margins, trees and vines were sliced off in mid-air on both sides.
    private func bleed(_ artwork: some View) -> some View {
        artwork
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 16)
                }
            }
            .padding(.horizontal, -Self.margin)
    }

    // MARK: - Open (screen 02)

    private var openState: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let status = vm.config.resolver.freeStatus(at: context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    banner(
                        eyebrow: String(localized: "○ Open", bundle: L10n.bundle, comment: "Banner eyebrow; keep the dot"),
                        eyebrowColor: PW.textLabel,
                        headline: String(localized: "In your hands.", bundle: L10n.bundle),
                        borderColor: PW.hairline,
                        glow: false,
                        detail: status.map {
                            let at = WidgetState.dayClock($0.ends, from: context.date)
                            let inn = WidgetState.compactDuration($0.remaining)
                            return String(localized: "Locks at \(at) · in \(inn)", bundle: L10n.bundle,
                                          comment: "A time, then a duration")
                        })

                    if let planned = plannedDayNow {
                        plannedDayRow(planned)
                            .padding(.top, 12)
                    }

                    if !(vm.config.schedule?.isEmpty ?? true) || !vm.config.dayExceptions.isEmpty {
                        WeekStrip(resolver: vm.config.resolver, week: DayKey.weekAhead(from: .today()))
                            .padding(.top, 20)
                    }

                    GroupedCard {
                        Button { showingPicker = true } label: {
                            NavRow(title: "Restricted apps",
                                   systemImage: "lock",
                                   iconColor: PW.textMuted,
                                   value: restrictedCountText)
                        }
                        .buttonStyle(.plain)
                        CardDivider()
                        NavigationLink { DayExceptionsView(vm: vm) } label: {
                            NavRow(title: "Days off & quiet days",
                                   systemImage: "calendar",
                                   iconColor: PW.textMuted,
                                   value: vm.config.dayExceptionsRowValue())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 18)

                    AccentButton(title: String(localized: "Edit schedule", bundle: L10n.bundle)) { showingSchedule = true }
                        .padding(.top, 18)
                }
                .padding(.horizontal, Self.margin)
                .padding(.bottom, 24)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // MARK: - Not armed yet

    private var setupState: some View {
        VStack(alignment: .leading, spacing: 0) {
            banner(eyebrow: String(localized: "○ Off", bundle: L10n.bundle, comment: "Banner eyebrow; keep the dot"),
                   eyebrowColor: PW.textLabel,
                   headline: String(localized: "Nothing is quiet yet.", bundle: L10n.bundle),
                   borderColor: PW.hairline,
                   glow: false,
                   detail: setupDetail)

            Spacer()

            if !vm.hasAppsSelected {
                AccentButton(title: String(localized: "Choose apps", bundle: L10n.bundle)) { showingPicker = true }
            } else if !vm.hasUnlockMethod {
                AccentButton(title: String(localized: "Set up a way back", bundle: L10n.bundle)) { showUnlockSetup = true }
            } else {
                AccentButton(title: String(localized: "Set a schedule", bundle: L10n.bundle)) { showingSchedule = true }
            }
        }
        .padding(.horizontal, Self.margin)
        .padding(.bottom, 24)
    }

    private var setupDetail: String {
        if !vm.hasAppsSelected {
            return String(localized: "First, choose the apps and categories to quiet.", bundle: L10n.bundle)
        }
        if !vm.hasUnlockMethod {
            return String(localized: "Now set up a way back — an NFC token or recovery codes.", bundle: L10n.bundle)
        }
        return String(localized: "Paint a schedule and it arms itself. There is no switch to forget.", bundle: L10n.bundle)
    }

    // MARK: - Shared pieces

    private func banner(eyebrow: String,
                        eyebrowColor: Color,
                        headline: String,
                        borderColor: Color,
                        glow: Bool,
                        detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(eyebrow)
                .font(.grotesk(13, weight: .bold))
                .tracking(2.4)
                .textCase(.uppercase)
                .foregroundStyle(eyebrowColor)
            Text(headline)
                .font(.spectral(26))
                .foregroundStyle(PW.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
            if let detail {
                Text(detail)
                    .font(.grotesk(13))
                    .foregroundStyle(PW.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(PW.surfaceRaised)
                .overlay {
                    if glow {
                        RoundedRectangle(cornerRadius: 18)
                            .fill(RadialGradient(
                                colors: [PW.dawnGlow.opacity(0.16), .clear],
                                center: .top, startRadius: 0, endRadius: 180))
                    }
                }
        }
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(borderColor, lineWidth: 1))
    }

    /// "● Planned · Demo day   Quiet all day ›" — the reason today doesn't
    /// follow the weekly grid, and the way to it. Tapping lands on that row in
    /// the planned-days list, pulsed so there is no hunting for it.
    private func plannedDayRow(_ e: DayException) -> some View {
        Button {
            openPlannedDay(PlannedDayRequest(dayID: e.id))
        } label: {
            HStack(spacing: 10) {
                Circle().fill(PW.sage).frame(width: 6, height: 6)
                Text(e.plannedLine())
                    .font(.grotesk(15))
                    .foregroundStyle(PW.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                // The kind sits after the name when there is a name; when the
                // note is empty the kind *is* the name and would repeat.
                if e.callout() != e.treatment.title() {
                    Text(e.treatment.title())
                        .font(.grotesk(13))
                        .foregroundStyle(PW.textMuted)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(PW.textFaint)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(PW.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(PW.sage.opacity(0.35), lineWidth: 1))
        .accessibilityHint(Text("Opens this planned day", comment: "Accessibility hint on the Home callout row"))
    }

    /// Whether one of Home's own sheets is up, hiding anything pushed below it.
    private var isCovered: Bool { showingPicker || showingDisableSheet || showUnlockSetup }

    /// Pushes the planned-days list with the requested day pulsing. Pops the
    /// schedule first: two `isPresented` destinations true at once is a state
    /// the stack can't show, and a widget tap can arrive with the schedule open.
    /// Under a sheet it waits rather than closing it: closing the app picker
    /// would commit a selection the user hasn't finished.
    private func openPlannedDay(_ request: PlannedDayRequest) {
        guard !isCovered else {
            heldPlannedDay = request
            return
        }
        showingSchedule = false
        plannedDayRequest = request
        showingPlannedDays = true
    }

    private func progressBar(elapsed: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(LinearGradient(colors: [PW.moss, PW.dawnGlow],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(0, geo.size.width * min(max(elapsed, 0), 1)))
            }
        }
        .frame(height: 6)
    }

    private var restrictedCountText: String {
        let s = vm.config.selection
        let total = s.applicationTokens.count + s.categoryTokens.count + s.webDomainTokens.count
        return String(localized: "\(total) apps", bundle: L10n.bundle, comment: "How many apps are chosen; has a plural rule")
    }

    /// Applies a picker change. While Paperweight is active, *removing* any app
    /// or category requires an NFC token scan first (adding is always allowed);
    /// an unverified removal is reverted.
    private func commitSelectionChange() {
        let old = selectionSnapshot ?? FamilyActivitySelection()
        let new = vm.config.selection
        let removedSomething =
            !old.applicationTokens.isSubset(of: new.applicationTokens) ||
            !old.categoryTokens.isSubset(of: new.categoryTokens) ||
            !old.webDomainTokens.isSubset(of: new.webDomainTokens)

        guard vm.config.isEnabled, removedSomething else {
            vm.saveSelection()
            return
        }

        // Don't persist/apply the reduced set until the token is verified — the
        // old shield stays in force during the scan.
        Task { @MainActor in
            let unlock = UnlockService(nfcService: NFCService.shared)
            do {
                try await unlock.verifyTag()
                vm.saveSelection()   // verified — keep the change
            } catch is CancellationError {
                vm.config.selection = old
                vm.saveSelection()
            } catch {
                vm.config.selection = old
                vm.saveSelection()
                selectionRevertMessage = String(localized: "Removing a quiet app needs your NFC token. Your list is unchanged.", bundle: L10n.bundle)
            }
        }
    }

    // MARK: - Shortcuts (unchanged behavior)

    private func enable() async {
        guard vm.hasAppsSelected else { showNeedsApps = true; return }
        guard vm.hasUnlockMethod else { showNeedsUnlock = true; return }
        await vm.setEnabled(true)
        ScheduleService.shared.sync(config: vm.config)
    }

    private func handlePendingShortcut() {
        guard let type = shortcutManager.pendingShortcutType else { return }
        shortcutManager.pendingShortcutType = nil
        DispatchQueue.main.async {
            switch type {
            case "enable-paperweight": Task { await enable() }
            case "disable-paperweight":
                showingDisableSheet = true
            default: break
            }
        }
    }

    /// Handles a `paperweight://` deep link from the widget. The widget is
    /// read-only, so every destination is somewhere the user still has to act —
    /// none of these change state on their own.
    private func handleWidgetLink(_ url: URL) {
        guard url.scheme == "paperweight" else { return }
        DispatchQueue.main.async {
            switch url.host {
            case "choose-apps":
                showingPicker = true
            case "unlock-setup":
                showUnlockSetup = true
            case "unlock":
                showingDisableSheet = true
            case DayException.deepLinkHost:
                // A widget tapped while a planned day was in force. An id the
                // list no longer has (the day was removed) still opens the list;
                // nothing pulses.
                openPlannedDay(PlannedDayRequest(dayID: DayException.plannedDayID(from: url)))
            default:
                break   // "home" — the root is already what's on screen
            }
        }
    }

    private func updateShortcutItems(isEnabled: Bool) {
        UIApplication.shared.shortcutItems = isEnabled
            ? [UIApplicationShortcutItem(
                type: "disable-paperweight",
                localizedTitle: String(localized: "Turn Off Paperweight", bundle: L10n.bundle, comment: "Home Screen quick action"),
                localizedSubtitle: String(localized: "Requires NFC token", bundle: L10n.bundle, comment: "Home Screen quick action subtitle"),
                icon: UIApplicationShortcutIcon(systemImageName: "lock.slash"), userInfo: nil)]
            : [UIApplicationShortcutItem(
                type: "enable-paperweight",
                localizedTitle: String(localized: "Turn On Paperweight", bundle: L10n.bundle, comment: "Home Screen quick action"),
                localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "lock.fill"), userInfo: nil)]
    }
}

// MARK: - Restricted tokens list

/// Enumerates the actual restricted apps/categories using FamilyControls' own
/// `Label(token)` views (real names + icons). App names are privacy-gated and
/// can't be read as strings, so we render the system labels directly.
struct RestrictedTokensList: View {
    let selection: FamilyActivitySelection
    private let limit = 6

    var body: some View {
        let apps = Array(selection.applicationTokens)
        let cats = Array(selection.categoryTokens)
        let webs = Array(selection.webDomainTokens)
        let total = apps.count + cats.count + webs.count

        return VStack(spacing: 0) {
            ForEach(apps.prefix(limit), id: \.self) { token in
                tokenRow { Label(token) }
            }
            ForEach(cats.prefix(max(0, limit - apps.count)), id: \.self) { token in
                tokenRow { Label(token) }
            }
            ForEach(webs.prefix(max(0, limit - apps.count - cats.count)), id: \.self) { token in
                tokenRow { Label(token) }
            }
            if total > limit {
                tokenRow {
                    Text("+\(total - limit) more")
                        .font(.grotesk(12.5)).foregroundStyle(PW.textMuted)
                }
            }
        }
    }

    private func tokenRow<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .font(.grotesk(14))
            .foregroundStyle(PW.textPrimary)
            .labelStyle(.titleAndIcon)
            .imageScale(.small)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.vertical, 9)
            .overlay(alignment: .top) { CardDivider() }
    }
}
