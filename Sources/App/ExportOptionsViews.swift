import SwiftUI

/// Which files a run writes. Set once and rarely touched again, so it lives a
/// tap away from the main screen instead of filling it.
struct FormatsView: View {
    @Bindable var model: ExportViewModel

    var body: some View {
        List {
            Section {
                ForEach(ExportFormat.allCases) { format in
                    let chosen = model.plan.formats.contains(format)
                    Button {
                        model.toggle(format)
                    } label: {
                        HStack(spacing: 12) {
                            GlowIcon(format.symbol, tint: Palette.Tint.formats)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(format.title)
                                Text(format.detail)
                                    .font(.footnote)
                                    .foregroundStyle(Palette.label)
                            }
                            Spacer(minLength: 12)
                            Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                .font(.title3)
                                .foregroundStyle(chosen ? Palette.glow : Palette.caption)
                                .contentTransition(.symbolEffect(.replace))
                        }
                        .contentShape(.rect)
                    }
                    .foregroundStyle(.primary)
                    .accessibilityIdentifier("format.\(format.rawValue)")
                    .accessibilityAddTraits(chosen ? [.isSelected] : [])
                }
            } footer: {
                Text("All chosen formats are written in one pass.")
            }
            .listRowBackground(Palette.surface)
        }
        .groundedList()
        .sensoryFeedback(.selection, trigger: model.plan.formats)
        .navigationTitle("Formats")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Everything besides the sample types: records that are not one value at one
/// time, and the facts on the Me card.
struct OtherDataView: View {
    @Bindable var model: ExportViewModel

    var body: some View {
        List {
            Section {
                Toggle(isOn: $model.plan.includeWorkouts) {
                    GlowLabel("Workouts", symbol: "figure.run", tint: Palette.Tint.workouts)
                }
                Toggle(isOn: $model.plan.includeRoutes) {
                    GlowLabel("GPS routes", symbol: "map", tint: Palette.Tint.workouts)
                }
                .disabled(!model.plan.includeWorkouts)
                Toggle(isOn: $model.plan.includeActivitySummaries) {
                    GlowLabel("Activity rings", symbol: "circle.circle", tint: Palette.Tint.health)
                }
                Toggle(isOn: $model.plan.includeElectrocardiograms) {
                    GlowLabel("Electrocardiograms", symbol: "waveform.path.ecg", tint: Palette.Tint.health)
                }
                Toggle(isOn: $model.plan.includeCorrelations) {
                    GlowLabel("Grouped readings", symbol: "square.stack.3d.up", tint: Palette.Tint.data)
                }
                Toggle(isOn: $model.plan.includeCharacteristics) {
                    GlowLabel("Date of birth, blood type", symbol: "person.text.rectangle", tint: Palette.Tint.data)
                }
            } footer: {
                Text("Grouped readings are blood pressure and meals, kept together.")
            }
            .listRowBackground(Palette.surface)
        }
        .groundedList()
        .navigationTitle("Other data")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: model.plan.includeWorkouts) { _, keepingWorkouts in
            if !keepingWorkouts { model.plan.includeRoutes = false }
        }
    }
}

extension ExportFormat {
    var symbol: String {
        switch self {
        case .ndjson: "curlybraces"
        case .csv: "tablecells"
        case .xml: "chevron.left.forwardslash.chevron.right"
        case .sqlite: "cylinder.split.1x2"
        }
    }
}

extension ExportPlan {
    static let otherDataTotal = 6

    /// The switches of `OtherDataView`, counted for its summary row.
    var otherDataCount: Int {
        [includeWorkouts, includeRoutes, includeActivitySummaries,
         includeElectrocardiograms, includeCorrelations, includeCharacteristics].filter { $0 }.count
    }
}
