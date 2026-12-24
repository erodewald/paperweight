import SwiftUI

/// Throwaway: opens one screen with seeded data for screenshots.
@MainActor enum Shot {
    static let name = ProcessInfo.processInfo.environment["PW_SCREEN"] ?? ""
    static func seed() {
        guard !name.isEmpty else { return }
        var c = PaperweightConfig()
        let cal = Calendar.current
        let n = cal.dateComponents([.weekday, .hour], from: Date())
        let nowSlot = ((n.weekday! - 1) * 48 + n.hour! * 2)
        func quiet(_ from: Int, _ to: Int) -> Set<Int> {
            var s = Set(0..<336)
            for d in 0..<7 { for h in from..<to { s.remove((nowSlot + d * 48 + h + 336) % 336) } }
            return s
        }
        let locked = name.hasPrefix("locked")
        c.schedule = PaperweightSchedule(freeSlots: locked ? quiet(-4, 7) : quiet(6, 22))
        c.isEnabled = true
        if name.hasPrefix("setup") { c = PaperweightConfig() }
        if name == "locked-simple" { c.quietTheme = .simple }
        if name == "locked-overgrown" { c.quietTheme = .overgrown }
        if !name.contains("empty") && !name.hasPrefix("setup") {
            c.registeredNFCTagUID = "04A2B3C4D5E680"
            c.recoveryCodes = RecoveryCodeService.generateCodes().map(\.model)
            var d = DayKey.today().next()
            c.dayExceptions.append(DayException(id: UUID(), firstDay: d, lastDay: d, treatment: .openAllDay, note: "Christmas", createdAt: Date()))
            for _ in 0..<3 { d = d.next() }
            let e = d.next().next()
            c.dayExceptions.append(DayException(id: UUID(), firstDay: d, lastDay: e, treatment: .likeWeekday(0), note: "Visiting the grandparents up north", createdAt: Date()))
            d = e.next().next()
            c.dayExceptions.append(DayException(id: UUID(), firstDay: d, lastDay: d, treatment: .quietAllDay, note: "", createdAt: Date()))
        }
        if name == "disable-pending" { c.unlockRequestedAt = Date() }
        try? ConfigStore().save(c)
    }
}

struct ShotRoot: View {
    @StateObject private var vm = HomeViewModel(familyService: FamilyControlsService())
    @State private var up = true
    private var base: String { Shot.name.replacingOccurrences(of: "@bottom", with: "") }
    var body: some View {
        if Shot.name.hasSuffix("@bottom") { content.defaultScrollAnchor(.bottom) } else { content }
    }
    @ViewBuilder private var content: some View {
        switch base {
        case "settings": nav { SettingsView(vm: vm, showingPicker: .constant(false), onTurnOff: {}) }
        case "schedule": nav { ScheduleView(vm: vm) }
        case "days", "days-empty": nav { DayExceptionsView(vm: vm) }
        case "nfc", "nfc-empty": nav { NFCSetupView(vm: vm) }
        case "guide": nav { NFCBuyingGuideView() }
        case "theme": nav { QuietThemePicker(vm: vm) }
        case "translations": nav { TranslationsView() }
        case "unlock": nav { UnlockView(vm: vm) }
        case "addday": sheet { AddDayExceptionSheet(vm: vm, editing: nil) }
        case "editday": sheet { AddDayExceptionSheet(vm: vm, editing: vm.config.dayExceptions[1]) }
        case "disable", "disable-pending": sheet { DisablePaperweightSheet(vm: vm) }
        case "recovery": sheet { RecoveryCodeEntryView(vm: vm, onSuccess: {}) }
        case "codes": sheet { RecoveryCodesView(codes: RecoveryCodeService.generateCodes().map(\.plain)) }
        default: HomeView()
        }
    }
    private func nav<V: View>(@ViewBuilder _ v: @escaping () -> V) -> some View {
        NavigationStack(path: .constant([1])) {
            Color.black.navigationDestination(for: Int.self) { _ in v() }
        }.tint(PW.sage)
    }
    private func sheet<V: View>(@ViewBuilder _ v: @escaping () -> V) -> some View {
        Color.black.ignoresSafeArea().sheet(isPresented: $up) { v().presentationDragIndicator(.visible) }
    }
}
