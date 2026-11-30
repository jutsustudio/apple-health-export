import SwiftUI

struct ResultView: View {
    @Bindable var model: ExportViewModel
    let result: ExportResult
    @Environment(\.dismiss) private var dismiss
    @State private var settings = UploadSettings.load()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // The counts are the answer to "did it work", so they lead
                    // the sheet instead of hiding in a four-row label list.
                    GlowCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(result.directory.lastPathComponent)
                                .overline()
                                .lineLimit(1)
                            Text(result.recordsWritten.formatted())
                                .font(Typo.hero)
                                .numeral(tracking: -1.2)
                            Text("Records")
                                .font(.footnote)
                                .foregroundStyle(.white.opacity(0.55))
                            HStack(spacing: 20) {
                                StatBlock(label: "Workouts", value: result.workoutsWritten.formatted())
                                StatBlock(label: "Size", value: result.bytes.formatted(.byteCount(style: .file)))
                                StatBlock(label: "Took",
                                          value: Duration.seconds(result.duration).formatted(.units()))
                            }
                            .padding(.top, 12)
                        }
                    }
                    .bareRow()
                }
                .listRowBackground(Palette.surface)

                Section("Files") {
                    ForEach(result.files.prefix(30), id: \.self) { url in
                        Label {
                            Text(url.lastPathComponent)
                                .font(.footnote.monospaced())
                        } icon: {
                            GlowIcon("doc", tint: Palette.Tint.files, size: 24)
                        }
                    }
                    if result.files.count > 30 {
                        Text("and \(result.files.count - 30) more")
                            .foregroundStyle(Palette.label)
                    }
                }
                .listRowBackground(Palette.surface)

                if !result.emptyTypes.isEmpty {
                    Section {
                        DisclosureGroup("\(result.emptyTypes.count) types had nothing recorded") {
                            Text(result.emptyTypes.map(ExportEngine.friendlyName).sorted()
                                .joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(Palette.label)
                        }
                        .tint(Palette.glow)
                    } footer: {
                        // An export that silently skipped half the store looks
                        // exactly like a complete one.
                        Text("Naming them is the only way to tell an empty type from a missing one.")
                    }
                    .listRowBackground(Palette.surface)
                }

                Section {
                    switch model.archiveState {
                    case .working:
                        HStack {
                            ProgressView()
                                .tint(Palette.glow)
                            Text("Packing the export…")
                                .foregroundStyle(Palette.label)
                        }
                    case .ready(let archive):
                        ShareLink(item: archive) {
                            GlowLabel("Share", symbol: "square.and.arrow.up", tint: Palette.glow)
                        }
                        .accessibilityIdentifier("share")
                    case .failed(let message):
                        Label(message, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.danger)
                    case .idle:
                        EmptyView()
                    }

                    if settings.isUsable {
                        if case .running(let fraction) = model.uploadState {
                            VStack(alignment: .leading, spacing: 6) {
                                ProgressView(value: fraction)
                                    .tint(Palette.Tint.upload)
                                Text("Sending — \(fraction.formatted(.percent.precision(.fractionLength(0))))")
                                    .font(.footnote)
                                    .foregroundStyle(Palette.label)
                                    .numeral()
                            }
                        } else {
                            Button {
                                model.upload(using: settings)
                            } label: {
                                Label {
                                    Text(uploadLabel)
                                } icon: {
                                    GlowIcon("arrow.up.to.line", tint: Palette.Tint.upload)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("The folder is also on this iPhone, in Files under On My iPhone → Health Export. Sharing sends a zip of it.")
                }
                .listRowBackground(Palette.surface)
                .animation(.smooth, value: model.archiveState)
            }
            .groundedList()
            // Packing starts as soon as the sheet opens: the answer to "what do
            // I do with this" should not be another button press.
            .task { await model.prepareArchive() }
            // Only the finish counts: the upload state changes on every percent.
            .sensoryFeedback(trigger: model.archiveState) { _, state in
                state.url == nil ? nil : .success
            }
            .sensoryFeedback(trigger: model.uploadState) { _, state in
                if case .done = state { .success } else { nil }
            }
            .navigationTitle("Done")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }

    private var uploadLabel: String {
        switch model.uploadState {
        case .idle: "Send to the server"
        case .running: "Sending…"
        case .done(let name): "Sent \(name)"
        case .failed(let message): message
        }
    }
}
