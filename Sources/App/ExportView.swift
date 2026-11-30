import SwiftUI

/// The screen is a list of decisions, so it is a List.
///
/// It was hand-drawn cards in a ScrollView before: a column of custom panels
/// with their own backgrounds, borders and hit areas. That bought a look and
/// cost everything the system gives away — row hit areas that cover the whole
/// row, section headers that stick, separators that respect the layout margins,
/// scroll behaviour that does not shift sideways when the title collapses, and
/// the glass the platform applies to a list of its own accord.
struct ExportView: View {
    @Bindable var model: ExportViewModel
    @State private var showingResult = false
    @State private var showingSettings = false
    /// Read once and after a run, never inside a body: measuring an export
    /// means walking a folder of a thousand files and a gigabyte.
    @State private var kept = (count: 0, bytes: Int64(0))

    /// A year back: far enough to be useful, near enough that the first run
    /// finishes while someone is still watching it.
    private static var defaultEarliest: Date {
        Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? Date()
    }

    var body: some View {
        NavigationStack {
            List {
                hero
                scope
                data
                keptSection
            }
            .groundedList()
            .contentMargins(.bottom, 72, for: .scrollContent)
            .scrollEdgeEffectStyle(.soft, for: .bottom)
            .sensoryFeedback(.success, trigger: model.result?.directory)
            // Every switch is kept the moment it moves, not at the next run.
            .onChange(of: model.plan) { _, _ in model.save() }
            .navigationTitle("Health Export")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    .accessibilityIdentifier("settings")
                }
            }
            .safeAreaInset(edge: .bottom) {
                RunBar(model: model)
            }
            .sheet(isPresented: $showingResult) {
                if let result = model.result {
                    ResultView(model: model, result: result)
                }
            }
            .sheet(isPresented: $showingSettings) {
                SettingsView(model: model)
            }
            .task { await measureKept() }
            .onChange(of: model.result?.directory) { _, directory in
                showingResult = directory != nil
            }
            .onChange(of: showingResult) { _, showing in
                // A run has just finished, or the list may have been pruned
                // from the screen the sheet covers.
                if !showing { Task { await measureKept() } }
            }
            .alert("Export failed", isPresented: $model.showingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
    }

    // MARK: - Sections

    /// Always first: what is about to leave, or what is leaving right now.
    private var hero: some View {
        Section {
            HeroCard(model: model, keptSummary: keptSummary)
                .bareRow()
        }
        .listRowBackground(Palette.surface)
    }

    /// What has already been written. Out of the way of the decisions above
    /// it, but not buried in Settings: a gigabyte a run is worth finding.
    private var keptSection: some View {
        Section {
            NavigationLink {
                ExportsView()
            } label: {
                LabeledContent {
                    Text(keptSummary)
                } label: {
                    GlowLabel("Past exports", symbol: "folder", tint: Palette.Tint.files)
                }
            }
            .accessibilityIdentifier("data.pastExports")
        }
        .listRowBackground(Palette.surface)
    }

    private var keptSummary: String {
        kept.count < 1
            ? "none"
            : "\(kept.count) · \(kept.bytes.formatted(.byteCount(style: .file)))"
    }

    private func measureKept() async {
        let measured = await Task.detached(priority: .utility) { () -> (Int, Int64) in
            let entries = ExportHistory().entries()
            return (entries.count, entries.reduce(Int64(0)) { $0 + $1.bytes })
        }.value
        kept = measured
    }

    private var scope: some View {
        Section {
            Picker("Scope", selection: $model.plan.scope) {
                Text("All data").tag(ExportScope.full)
                Text("New only").tag(ExportScope.incremental)
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            Toggle(isOn: Binding(
                get: { model.plan.startDate != nil },
                set: { model.setEarliest($0 ? Self.defaultEarliest : nil) }
            )) {
                GlowLabel("Only after a date", symbol: "calendar", tint: Palette.Tint.scope)
            }
            if let earliest = model.plan.startDate {
                DatePicker("Earliest",
                           selection: Binding(get: { earliest }, set: { model.setEarliest($0) }),
                           in: ...Date(),
                           displayedComponents: .date)
            }
        } header: {
            Text("Scope")
        } footer: {
            Text(model.plan.scope == .full
                 ? "Exports everything in Health."
                 : "Exports only what changed since the last export, deletions included.")
        }
        .listRowBackground(Palette.surface)
    }

    private var data: some View {
        Section("Data") {
            NavigationLink {
                TypePickerView(model: model)
            } label: {
                LabeledContent {
                    Text("\(model.selectedTypeCount) of \(model.allTypeCount)").numeral()
                } label: {
                    GlowLabel("Sample types", symbol: "heart.text.square", tint: Palette.Tint.health)
                }
            }
            .accessibilityIdentifier("data.sampleTypes")

            NavigationLink {
                OtherDataView(model: model)
            } label: {
                LabeledContent {
                    Text("\(model.plan.otherDataCount) of \(ExportPlan.otherDataTotal)").numeral()
                } label: {
                    GlowLabel("Other data", symbol: "figure.run", tint: Palette.Tint.workouts)
                }
            }
            .accessibilityIdentifier("data.other")

            NavigationLink {
                FormatsView(model: model)
            } label: {
                LabeledContent {
                    Text(formatSummary).lineLimit(1)
                } label: {
                    GlowLabel("Formats", symbol: "doc.on.doc", tint: Palette.Tint.formats)
                }
            }
            .accessibilityIdentifier("data.formats")
        }
        .listRowBackground(Palette.surface)
    }

    private var formatSummary: String {
        ExportFormat.allCases.filter(model.plan.formats.contains).map(\.title).joined(separator: ", ")
    }

}

// MARK: - Hero

/// One card for the question the screen exists to answer: how much is going
/// out, then how far the run has come. It replaces a progress section that
/// appeared and disappeared, so the top of the list never jumps.
private struct HeroCard: View {
    let model: ExportViewModel
    let keptSummary: String

    var body: some View {
        GlowCard(tint: model.isRunning ? Palette.Tint.scope : Palette.glow) {
            VStack(alignment: .leading, spacing: 12) {
                if model.isRunning {
                    running
                } else {
                    idle
                }
            }
        }
        .animation(.smooth, value: model.isRunning)
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Ready").overline()
                Text("\(model.selectedTypeCount)")
                    .font(Typo.hero)
                    .numeral(tracking: -1.2)
                Text("of \(model.allTypeCount) types")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.55))
            }
            HStack(alignment: .top, spacing: 28) {
                StatBlock(label: "Past exports", value: keptSummary)
                StatBlock(label: "Formats", value: "\(model.plan.formats.count)")
            }
        }
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.progress.stage)
                    .overline()
                    .lineLimit(1)
                Text(model.progress.recordsWritten.formatted())
                    .font(Typo.hero)
                    .numeral(tracking: -1.2)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
            }
            ProgressView(value: model.progress.fraction)
                .tint(.white)
            HStack(alignment: .top, spacing: 28) {
                StatBlock(label: "Types",
                          value: "\(model.progress.typesDone)/\(model.progress.typesTotal)")
                StatBlock(label: "Size",
                          value: model.progress.bytesWritten.formatted(.byteCount(style: .file)))
                if let startedAt = model.startedAt {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Time").overline()
                        Text(startedAt, style: .timer)
                            .font(Typo.stat)
                            .monospacedDigit()
                    }
                }
            }
        }
    }
}

// MARK: - Bottom bar

/// One control. What is happening is reported by the card at the top of the
/// list, so the bar does not repeat it.
private struct RunBar: View {
    @Bindable var model: ExportViewModel

    /// Nothing selected means a run that would write an empty folder.
    private var nothingChosen: Bool {
        model.selectedTypeCount == 0 && model.plan.otherDataCount == 0
    }

    var body: some View {
        Button {
            if model.isRunning { model.cancel() } else { model.start() }
        } label: {
            Label(model.isRunning ? "Stop" : "Export",
                  systemImage: model.isRunning ? "stop.fill" : "square.and.arrow.down")
                .font(.headline)
                .contentTransition(.symbolEffect(.replace))
                .frame(maxWidth: .infinity)
        }
        // Prominent glass for the one primary action; plain glass for Stop, so
        // the screen never shows two loud buttons. Dark text keeps the label
        // legible on the bright tint.
        .modifier(ActionButtonStyle(prominent: !model.isRunning))
        .foregroundStyle(model.isRunning ? Palette.danger : .black)
        .tint(model.isRunning ? Palette.danger : Palette.glow)
        .controlSize(.large)
        .disabled(!model.isRunning && nothingChosen)
        .accessibilityIdentifier("run")
        .padding(.horizontal, 20)
        .padding(.bottom, 8)
        .sensoryFeedback(trigger: model.isRunning) { _, running in
            running ? .start : .stop
        }
    }
}
