import SwiftUI

/// The type list, grouped the way the SDK header groups it.
///
/// A hundred and ninety switches would be unusable flat, and the header's own
/// section comments ("Heart", "Nutrition", "Symptoms") are a better grouping
/// than anything invented here.
struct TypePickerView: View {
    @Bindable var model: ExportViewModel
    @State private var query = ""
    /// Nil until asked. Most of a stock library is empty, and until something
    /// checks, the list gives no hint which hundred of these are worth having.
    @State private var withData: Set<String>?
    @State private var scanned = (done: 0, total: 0)
    @State private var scanning = false

    private struct Row: Identifiable {
        let id: String
        let title: String
        let subtitle: String
    }

    private var groups: [(String, [Row])] {
        var buckets: [String: [Row]] = [:]
        for quantity in HealthTypeCatalog.availableQuantities {
            buckets[quantity.group, default: []].append(
                Row(id: quantity.rawIdentifier,
                    title: ExportEngine.friendlyName(quantity.rawIdentifier),
                    subtitle: quantity.unit)
            )
        }
        for category in HealthTypeCatalog.availableCategories {
            buckets[category.group, default: []].append(
                Row(id: category.rawIdentifier,
                    title: ExportEngine.friendlyName(category.rawIdentifier),
                    subtitle: "category")
            )
        }
        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()
        return buckets
            .map { group, rows in
                let filtered = needle.isEmpty ? rows : rows.filter { $0.title.lowercased().contains(needle) }
                return (group, filtered.sorted { $0.title < $1.title })
            }
            .filter { !$0.1.isEmpty }
            .sorted { $0.0 < $1.0 }
    }

    var body: some View {
        List {
            Section {
                if scanning {
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(scanned.done),
                                     total: Double(max(scanned.total, 1)))
                            .tint(Palette.Tint.health)
                        Text("Looking — \(scanned.done) of \(scanned.total)")
                            .font(.footnote)
                            .foregroundStyle(Palette.label)
                            .numeral()
                    }
                } else if let withData {
                    LabeledContent("Types holding data") {
                        Text("\(withData.count)").numeral()
                    }
                    Button("Select only these") {
                        model.plan.types = withData
                        model.save()
                    }
                    .disabled(withData.isEmpty)
                } else {
                    Button {
                        Task { await scan() }
                    } label: {
                        GlowLabel("Find what has data", symbol: "magnifyingglass", tint: Palette.Tint.health)
                    }
                }
            } footer: {
                Text(withData == nil
                     ? "Asks each type for a single sample. Most of a stock library is empty."
                     : "A type you have not allowed reads as empty here, because an export would get nothing from it either.")
            }
            .listRowBackground(Palette.surface)

            ForEach(groups, id: \.0) { group, rows in
                Section {
                    ForEach(rows) { row in
                        let chosen = model.plan.types.contains(row.id)
                        Button {
                            model.toggle(type: row.id)
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(row.title)
                                    Text(row.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(Palette.label)
                                }
                                Spacer(minLength: 12)
                                if withData?.contains(row.id) == false {
                                    Text("empty")
                                        .font(.caption2)
                                        .foregroundStyle(Palette.caption)
                                }
                                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(chosen ? Palette.glow : Palette.caption)
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .contentShape(.rect)
                        }
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier(row.id)
                        .accessibilityAddTraits(chosen ? [.isSelected] : [])
                    }
                } header: {
                    HStack {
                        Text(group)
                        Spacer()
                        Button(allSelected(rows) ? "None" : "All") {
                            toggle(rows)
                        }
                        .font(.caption.weight(.semibold))
                        .textCase(nil)
                        .tint(Palette.glow)
                    }
                }
                .listRowBackground(Palette.surface)
            }
        }
        .groundedList()
        .sensoryFeedback(.selection, trigger: model.plan.types)
        .searchable(text: $query, prompt: "Find a type")
        .navigationTitle("Sample types")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(model.selectedTypeCount == model.allTypeCount ? "Clear" : "Select all") {
                    model.selectAllTypes(model.selectedTypeCount != model.allTypeCount)
                }
            }
        }
        .overlay {
            if groups.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
    }

    private func scan() async {
        scanning = true
        scanned = (0, model.plan.types.count)
        let probe = TypeProbe()
        let found = await probe.scan(Array(model.plan.types)) { done, total in
            Task { @MainActor in scanned = (done, total) }
        }
        withData = found
        scanning = false
    }

    private func allSelected(_ rows: [Row]) -> Bool {
        rows.allSatisfy { model.plan.types.contains($0.id) }
    }

    private func toggle(_ rows: [Row]) {
        model.setTypes(rows.map(\.id), chosen: !allSelected(rows))
    }
}
