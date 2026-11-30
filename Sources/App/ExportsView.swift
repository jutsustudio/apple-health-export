import SwiftUI

/// What is already on the phone, and the way to get rid of it.
struct ExportsView: View {
    @State private var entries: [ExportHistory.Entry] = []
    @State private var confirmingDeleteAll = false
    private let history = ExportHistory()

    var body: some View {
        List {
            if !entries.isEmpty {
                Section {
                    ForEach(entries) { entry in
                        HStack(spacing: 12) {
                            GlowIcon("doc.zipper", tint: Palette.Tint.files)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.created, format: .dateTime.year().month().day().hour().minute())
                                    .numeral()
                                Text(entry.bytes.formatted(.byteCount(style: .file)))
                                    .font(.footnote)
                                    .foregroundStyle(Palette.label)
                                    .numeral()
                            }
                        }
                        .accessibilityIdentifier("export.\(entry.name)")
                    }
                    .onDelete(perform: delete)
                } footer: {
                    Text("\(entries.count) on this iPhone, \(history.total().formatted(.byteCount(style: .file))) in all. Swipe a row to remove it.")
                        .numeral()
                }
                .listRowBackground(Palette.surface)

                Section {
                    Button("Delete all", role: .destructive) { confirmingDeleteAll = true }
                }
                .listRowBackground(Palette.surface)
            }
        }
        .groundedList()
        .overlay {
            if entries.isEmpty {
                ContentUnavailableView(
                    "No exports yet",
                    systemImage: "tray",
                    description: Text("A finished export is kept here and in Files until you remove it.")
                )
            }
        }
        .navigationTitle("Exports")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { EditButton().disabled(entries.isEmpty) }
        .task { reload() }
        .confirmationDialog("Delete every export?", isPresented: $confirmingDeleteAll, titleVisibility: .visible) {
            Button("Delete \(entries.count)", role: .destructive) {
                try? history.removeAll()
                reload()
            }
        } message: {
            Text("The files go for good. Anything you have already shared or uploaded is untouched.")
        }
    }

    private func reload() {
        entries = history.entries()
    }

    private func delete(at offsets: IndexSet) {
        for index in offsets {
            try? history.remove(entries[index])
        }
        reload()
    }
}
