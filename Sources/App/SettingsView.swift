import SwiftUI

/// Two things live here: the daily backup and what stays on the phone.
/// Anything that is not a decision a person makes stays off this screen.
struct SettingsView: View {
    @Bindable var model: ExportViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var settings = UploadSettings.load()
    @State private var automatic = AutomaticExport().isEnabled
    @State private var keep = AutomaticExport().keep
    @State private var confirmingReset = false
    private let outcome = AutomaticExport().lastOutcome

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                backup
                storage
                Section {
                    LabeledContent {
                        Text(version).numeral()
                    } label: {
                        GlowLabel("Version", symbol: "app.badge", tint: Palette.Tint.formats)
                    }
                }
                .listRowBackground(Palette.surface)
            }
            .groundedList()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sensoryFeedback(.selection, trigger: automatic)
            .sensoryFeedback(.selection, trigger: keep)
            .onChange(of: settings) { _, new in
                new.save()
                // The destination may have just appeared or gone away under a
                // request that is already queued.
                AutomaticExportTask.reschedule()
            }
            .onChange(of: automatic) { _, wanted in
                AutomaticExport().isEnabled = wanted
                AutomaticExportTask.reschedule()
            }
            .onChange(of: keep) { _, count in
                AutomaticExport().keep = count
            }
            .confirmationDialog("Read everything next time?",
                                isPresented: $confirmingReset, titleVisibility: .visible) {
                Button("Reset", role: .destructive) { model.forgetSavedPosition() }
            }
        }
    }

    // MARK: - Sections

    private var backup: some View {
        Section {
            // Never disabled: a switch that ignores a tap reads as broken.
            Toggle(isOn: $automatic) {
                GlowLabel("Daily backup", symbol: "clock.arrow.circlepath", tint: Palette.Tint.upload)
            }
            .accessibilityIdentifier("settings.automatic")

            field("link") {
                TextField("Server address", text: $settings.endpoint)
                    .keyboardType(.URL)
            }
            field("person") {
                TextField("User", text: $settings.username)
            }
            field("key") {
                SecureField("Password", text: $settings.password)
            }

            if automatic && !settings.isUsable {
                Label("Add a server address to start backups.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Palette.Tint.workouts)
            }
            if let outcome {
                LabeledContent {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(outcome.ranAt, format: .dateTime.month().day().hour().minute())
                            .numeral()
                        Text(outcome.failure ?? outcome.bytes.formatted(.byteCount(style: .file)))
                            .font(.caption)
                            .foregroundStyle(outcome.failure == nil ? Palette.label : Palette.danger)
                            .multilineTextAlignment(.trailing)
                    }
                } label: {
                    GlowLabel("Last backup", symbol: "checkmark.seal", tint: Palette.Tint.upload)
                }
            }
        } header: {
            Text("Backup")
        } footer: {
            Text("Sends new data to a WebDAV folder (Nextcloud, NAS) about once a day. The password stays in the Keychain.")
        }
        .listRowBackground(Palette.surface)
    }

    private var storage: some View {
        Section {
            Picker(selection: $keep) {
                Text("All").tag(0)
                Text("Last one").tag(1)
                Text("Last 3").tag(3)
                Text("Last 5").tag(5)
            } label: {
                GlowLabel("Keep exports", symbol: "internaldrive", tint: Palette.Tint.files)
            }
            Button(role: .destructive) {
                confirmingReset = true
            } label: {
                GlowLabel("Read everything next time", symbol: "arrow.counterclockwise", tint: Palette.danger)
            }
        } header: {
            Text("On this iPhone")
        } footer: {
            Text("Older exports are deleted when a new one finishes.")
        }
        .listRowBackground(Palette.surface)
    }

    private func field<Content: View>(_ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 12) {
            GlowIcon(symbol, tint: Palette.Tint.upload)
            content()
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
        }
    }
}
