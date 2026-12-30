import SwiftUI

struct DisablePaperweightSheet: View {
    @ObservedObject var vm: HomeViewModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var unlockService = UnlockService(
        nfcService: NFCService.shared,
        restrictionService: RestrictionService()
    )
    @State private var showingRecoveryEntry = false
    @State private var requestingCoolOff = false
    @State private var error: Error?

    var body: some View {
        NavigationStack {
            // Fills the sheet as before, and scrolls once large text outgrows it
            // rather than truncating the way out.
            GeometryReader { geo in
                ScrollView {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)

                        // Broken padlock — "turn off entirely" — distinct from the
                        // closed padlock the Emergency-unlock screen carries.
                        GlyphOrb(size: 76, systemName: "lock.slash", tint: PW.clay)
                            .padding(.bottom, 20)
                        Text("Turn off Paperweight")
                            .font(.spectral(25)).foregroundStyle(PW.textPrimary)
                            .multilineTextAlignment(.center)
                        Text("Scan your NFC token to remove all restrictions. The forest stops growing.")
                            .font(.grotesk(13.5)).foregroundStyle(PW.textMuted)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 10).padding(.horizontal, 20)

                        Spacer(minLength: 24)

                        // Three actions, descending in visual weight: filled clay,
                        // then outlined, then plain text. All clay, never sage —
                        // this whole screen is an exit. AccentButton is sage-filled
                        // and doesn't belong here.
                        let canScan = vm.config.registeredNFCTagUID != nil
                        Button { Task { await scanAndDisable() } } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "wave.3.right").font(.system(size: 17, weight: .medium))
                                Text("Scan NFC token…").font(.grotesk(15, weight: .semibold))
                            }
                            .foregroundStyle(PW.clay)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 48)
                            .background(PW.clay.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                            .opacity(canScan ? 1 : 0.4)
                        }
                        .buttonStyle(.plain)
                        .disabled(!canScan)
                        .padding(.bottom, 12)

                        Button { showingRecoveryEntry = true } label: {
                            Text("Use a recovery code")
                                .font(.grotesk(14, weight: .semibold))
                                .foregroundStyle(PW.textMuted)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 46)
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.white.opacity(0.12), lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 12)

                        Button { dismiss() } label: {
                            Text("Not now")
                                .font(.grotesk(15, weight: .semibold))
                                .foregroundStyle(PW.textMuted)
                                .frame(maxWidth: .infinity)
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)

                        Divider().overlay(PW.hairline).padding(.top, 22)

                        coolOffSection.padding(.top, 18)

                        Spacer(minLength: 8)
                    }
                    .padding(.horizontal, 26)
                    .padding(.bottom, 30)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            .background(PW.surfaceRaised.ignoresSafeArea())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.foregroundStyle(PW.textMuted)
                }
            }
            .confirmationDialog("Start timed unlock?", isPresented: $requestingCoolOff, titleVisibility: .visible) {
                Button("Start \(vm.config.coolOffDays)-day Cool-off") { vm.requestCoolOffUnlock() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Paperweight stays on and keeps enforcing your schedule. After \(coolOffLabel) it lifts automatically. Use this only if your token is lost — scanning it or a recovery code unlocks immediately.")
            }
            .sheet(isPresented: $showingRecoveryEntry) {
                RecoveryCodeEntryView(vm: vm, onSuccess: { dismiss() })
                    .presentationDragIndicator(.visible)
            }
            .alert("Error", isPresented: Binding(
                get: { error != nil }, set: { if !$0 { error = nil } }
            )) { Button("OK", role: .cancel) {} } message: { Text(error?.localizedDescription ?? "") }
        }
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
    }

    private var coolOffLabel: String {
        String(localized: "\(vm.config.coolOffDays) days", bundle: L10n.bundle, comment: "Duration in whole days; has a plural rule")
    }

    @ViewBuilder
    private var coolOffSection: some View {
        if vm.isCoolOffPending, let release = vm.config.coolOffReleaseDate {
            VStack(spacing: 8) {
                Label("Timed unlock in progress", systemImage: "hourglass")
                    .font(.grotesk(13.5, weight: .semibold)).foregroundStyle(PW.clay)
                Text("Lifts \(release.formatted(.relative(presentation: .named))) (\(release.formatted(date: .abbreviated, time: .shortened))).",
                     comment: "A relative time ('in 2 days'), then the exact date and time")
                    .font(.grotesk(13)).foregroundStyle(PW.textLabel)
                    .multilineTextAlignment(.center)
                Button("Cancel timed unlock") { vm.cancelCoolOffUnlock() }
                    .font(.grotesk(13)).foregroundStyle(PW.clay)
            }
            .frame(maxWidth: .infinity)
        } else {
            VStack(spacing: 4) {
                Button { requestingCoolOff = true } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "clock.arrow.circlepath").font(.system(size: 13))
                        Text("Lost your token? Start timed unlock").font(.grotesk(13))
                    }
                    .foregroundStyle(PW.clay)
                }
                .buttonStyle(.plain)
                Text("Releases on its own after a \(vm.config.coolOffDays)-day cool-off.")
                    .font(.grotesk(13)).foregroundStyle(PW.textLabel)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private func scanAndDisable() async {
        do {
            // Tapping the registered token is itself the confirmation — no
            // second "are you sure" prompt.
            try await unlockService.verifyTag()
            try? await vm.disablePaperweight()
            ScheduleService.shared.sync(config: vm.config)
            dismiss()
        } catch is CancellationError {
        } catch { self.error = error }
    }
}

struct RecoveryCodeEntryView: View {
    @ObservedObject var vm: HomeViewModel
    let onSuccess: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var codeInput = ""
    @State private var showingInvalidAlert = false
    @State private var dissolving = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Spacer()

                GlyphOrb(size: 72, systemName: "key.fill", tint: PW.dawnGlow)
                    .padding(.bottom, 20)
                Text(dissolving ? "Unlocked" : "Recovery code")
                    .font(.spectral(24)).foregroundStyle(PW.textPrimary)
                    .animation(.easeInOut, value: dissolving)
                Text(dissolving
                     ? "That code is spent. Paperweight is off."
                     : "Enter one of the single-use codes you saved. This will permanently disable Paperweight.")
                    .font(.grotesk(13)).foregroundStyle(PW.textMuted)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 10).padding(.horizontal, 20)

                if dissolving {
                    DissolveText(text: codeInput, dissolve: true)
                        .frame(height: 56)
                        .padding(.horizontal, 24).padding(.top, 28)
                } else {
                    TextField("Code", text: $codeInput,
                              prompt: Text("XXXXX-XXXXX", comment: "Recovery code shape; do not translate").foregroundColor(PW.textFaint))
                        .labelsHidden()
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.characters)
                        .font(.grotesk(20, weight: .semibold))
                        .foregroundStyle(PW.textPrimary)
                        .tracking(0.14 * 20)
                        .multilineTextAlignment(.center)
                        .onChange(of: codeInput) { _, newValue in
                            // Drop anything that can't be in a code (handles paste
                            // of arbitrary text) and cap the length.
                            let cleaned = Self.sanitize(newValue)
                            if cleaned != codeInput { codeInput = cleaned }
                        }
                        .padding()
                        .background(PW.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(PW.hairline, lineWidth: 1))
                        .overlay(alignment: .trailing) {
                            if !codeInput.isEmpty {
                                Button { codeInput = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(PW.textFaint)
                                }
                                .buttonStyle(.plain)
                                .padding(.trailing, 14)
                            }
                        }
                        .padding(.horizontal, 24).padding(.top, 28)

                    AccentButton(title: String(localized: "Verify & disable Paperweight", bundle: L10n.bundle),
                                 enabled: !codeInput.trimmingCharacters(in: .whitespaces).isEmpty) {
                        verifyAndDisable()
                    }
                    .padding(.horizontal, 24).padding(.top, 18)
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(PW.surfaceRaised.ignoresSafeArea())
            .navigationTitle("Recovery Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !dissolving {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }.foregroundStyle(PW.textMuted)
                    }
                }
            }
            .alert("Invalid Code", isPresented: $showingInvalidAlert) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("That code is incorrect or has already been used.")
            }
        }
        .interactiveDismissDisabled(dissolving)
    }

    // Valid code alphabet (no ambiguous chars) plus the separator; codes are
    // 10 chars + one dash, so 11 is the cap.
    private static let allowed = Set("ABCDEFGHJKLMNPQRSTUVWXYZ23456789-")
    private static func sanitize(_ s: String) -> String {
        String(s.uppercased().filter { allowed.contains($0) }.prefix(11))
    }

    private func verifyAndDisable() {
        guard let codeID = RecoveryCodeService.verify(codeInput, against: vm.config.recoveryCodes) else {
            showingInvalidAlert = true
            return
        }
        // Invalidate + disable immediately so the code is spent even if the app
        // is killed mid-animation, then play the dissolve and exit.
        vm.disableWithRecoveryCode(codeID)
        ScheduleService.shared.sync(config: vm.config)
        Task { @MainActor in
            withAnimation { dissolving = true }
            try? await Task.sleep(for: .seconds(1.3))
            dismiss()
            onSuccess()
        }
    }
}
