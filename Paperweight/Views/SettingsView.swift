import SwiftUI
import FamilyControls

/// Everything Home used to be. v2 moves the list behind a gear so Home can be a
/// state, not a menu — and this is where the escape hatch lives, which is why
/// the locked Home still carries a route here.
struct SettingsView: View {
    @ObservedObject var vm: HomeViewModel
    @Binding var showingPicker: Bool
    var onTurnOff: () -> Void
    @AppStorage(CrashReporting.optInKey) private var shareCrashReports = false
    #if DEBUG
    @ObservedObject private var debug = DebugSettings.shared
    #endif

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Restricted apps").pwScreenLabel()
                    .padding(.top, 6).padding(.bottom, 10)
                GroupedCard {
                    Button { showingPicker = true } label: {
                        NavRow(title: "Choose apps & categories",
                               systemImage: "app.badge.checkmark", showsChevron: true)
                    }
                    .buttonStyle(.plain)
                    if !vm.config.selection.isEmpty {
                        CardDivider()
                        RestrictedTokensList(selection: vm.config.selection)
                    }
                }

                Text("Configure").pwScreenLabel()
                    .padding(.top, 22).padding(.bottom, 10)
                GroupedCard {
                    NavigationLink { ScheduleView(vm: vm) } label: {
                        NavRow(title: "Schedule", value: scheduleStatusText)
                    }
                    CardDivider()
                    NavigationLink { DayExceptionsView(vm: vm) } label: {
                        NavRow(title: "Days off & quiet days", value: vm.config.dayExceptionsRowValue())
                    }
                    CardDivider()
                    NavigationLink { NFCSetupView(vm: vm) } label: {
                        NavRow(title: "NFC Token & Recovery")
                    }
                    CardDivider()
                    NavigationLink { QuietThemePicker(vm: vm) } label: {
                        NavRow(title: "Theme", value: vm.config.quietTheme.title)
                    }
                    CardDivider()
                    NavigationLink { TranslationsView() } label: {
                        NavRow(title: "Language & translations",
                               value: TranslationFeedback.languageName(TranslationFeedback.Context.current().appLanguage))
                    }
                    CardDivider()
                    NavigationLink { UnlockView(vm: vm) } label: {
                        NavRow(title: "Emergency unlock",
                               titleColor: showsArmedSections ? PW.textPrimary : PW.textFaint,
                               value: showsArmedSections ? nil : "Off",
                               valueColor: PW.textFaint,
                               showsChevron: showsArmedSections)
                    }
                    .disabled(!showsArmedSections)
                }

                if showsArmedSections {
                    Text("Deviation", comment: "Section heading over the options for turning Paperweight off early").pwScreenLabel()
                        .padding(.top, 22).padding(.bottom, 10)
                    GroupedCard {
                        Button(action: onTurnOff) {
                            NavRow(title: "Turn off Paperweight",
                                   titleColor: PW.clay,
                                   value: vm.isCoolOffPending ? "Cool-off running" : nil,
                                   valueColor: PW.clay,
                                   showsChevron: true)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if CrashReporting.isAvailable {
                    Text("Privacy", comment: "Section heading over the crash-report switch").pwScreenLabel()
                        .padding(.top, 22).padding(.bottom, 10)
                    GroupedCard {
                        Toggle(isOn: $shareCrashReports) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Share crash reports", comment: "Switch label: whether to send a report if the app crashes")
                                    .font(.grotesk(15))
                                    .foregroundStyle(PW.textPrimary)
                                Text("Off by default. If Paperweight crashes, a report is sent with no schedule, apps, NFC token or personal details.",
                                     comment: "Explains the crash-report switch; off by default; nothing personal is included")
                                    .font(.grotesk(13))
                                    .foregroundStyle(PW.textMuted)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .toggleStyle(PWToggleStyle())
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                        .onChange(of: shareCrashReports) { _, enabled in
                            CrashReporting.setEnabled(enabled)
                        }
                    }
                }

                #if DEBUG
                Text(verbatim: "Developer").pwScreenLabel()
                    .padding(.top, 22).padding(.bottom, 10)
                GroupedCard {
                    Toggle(isOn: $debug.forceArmed) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: "Show armed-only screens")
                                .font(.grotesk(15))
                                .foregroundStyle(PW.textPrimary)
                            Text(verbatim: "Reveals Emergency unlock and Turn off. Nothing is armed and nothing is quiet.")
                                .font(.grotesk(13))
                                .foregroundStyle(PW.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(PWToggleStyle())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)

                    CardDivider()

                    Toggle(isOn: $debug.forceQuiet) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(verbatim: "Force quiet screen")
                                .font(.grotesk(15))
                                .foregroundStyle(PW.textPrimary)
                            Text(verbatim: "Shows the quiet screen without arming anything. Nothing actually goes quiet.")
                                .font(.grotesk(13))
                                .foregroundStyle(PW.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .toggleStyle(PWToggleStyle())
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)

                    CardDivider()

                    Button {
                        Task { try? await vm.disablePaperweight() }
                    } label: {
                        NavRow(verbatim: "Turn off without a token",
                               titleColor: PW.clay,
                               showsChevron: false)
                    }
                    .buttonStyle(.plain)
                }

                Text(verbatim: "Debug builds only — none of this exists in a release build.")
                    .font(.grotesk(13))
                    .foregroundStyle(PW.textLabel)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 10)
                #endif

                // Quiet, and last on the screen. It exists so a support
                // conversation can start from "which build?" rather than a guess.
                Text(Self.versionLine)
                    .font(.grotesk(13))
                    .foregroundStyle(PW.textLabel)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 26)
                    .accessibilityLabel("Version \(Self.versionLine)")
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 30)
        }
        .scrollContentBackground(.hidden)
        .pwScreen()
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// Whether to show the sections that only exist once Paperweight is armed.
    private var showsArmedSections: Bool {
        #if DEBUG
        if debug.forceArmed { return true }
        #endif
        return vm.config.isEnabled
    }

    /// "Paperweight 1.1.0 (1042)" — read from the built bundle, so it always
    /// reflects what is actually installed rather than anything hardcoded.
    private static var versionLine: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "Paperweight \(version) (\(build))"
    }

    private var scheduleStatusText: String {
        guard let s = vm.config.schedule, !s.isEmpty else { return String(localized: "Set up", bundle: L10n.bundle, comment: "Status: this still needs setting up") }
        if vm.config.isEnabled && !vm.config.resolver.isFree(at: Date()) { return String(localized: "Quiet now", bundle: L10n.bundle) }
        return String(localized: "Ready", bundle: L10n.bundle, comment: "Status: set up and usable")
    }
}
