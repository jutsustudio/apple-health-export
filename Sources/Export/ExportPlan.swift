import Foundation

/// What the export writes. Several may run over a single pass of the data.
enum ExportFormat: String, CaseIterable, Sendable, Identifiable {
    case ndjson
    case csv
    case xml
    case sqlite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ndjson: "NDJSON"
        case .csv: "CSV"
        case .xml: "Apple XML"
        case .sqlite: "SQLite"
        }
    }

    var detail: String {
        switch self {
        case .ndjson: "One file per type, one sample per line. Streams into anything."
        case .csv: "One file per type. Opens in a spreadsheet."
        case .xml: "The layout Apple's own export uses, for tools that expect it."
        case .sqlite: "Daily totals in the healthkit-rs schema, ready to query."
        }
    }
}

/// Whether to read everything, or only what arrived since the last run.
enum ExportScope: String, Sendable {
    /// Ignore stored anchors and walk the whole store.
    case full
    /// Resume from the stored anchor of each type.
    case incremental
}

struct ExportPlan: Sendable, Equatable {
    var scope: ExportScope = .full
    var formats: Set<ExportFormat> = [.ndjson, .sqlite]
    /// Quantity and category identifiers to read, as raw strings.
    var types: Set<String>
    var includeCorrelations = true
    var includeWorkouts = true
    var includeRoutes = true
    var includeActivitySummaries = true
    var includeElectrocardiograms = true
    var includeCharacteristics = true
    /// Nil means no lower bound, which is what a first export wants.
    var startDate: Date?

    /// How many samples one anchored query returns before the batch is written
    /// and released. Small enough that a batch of the largest sample type still
    /// fits comfortably; large enough that the round trip is not the bottleneck.
    var batchSize = 5_000

    static func everything() -> ExportPlan {
        let quantity = HealthTypeCatalog.availableQuantities.map(\.rawIdentifier)
        let category = HealthTypeCatalog.availableCategories.map(\.rawIdentifier)
        return ExportPlan(types: Set(quantity + category))
    }
}

/// Progress, reported often enough for a bar to move and cheap enough that
/// reporting it is not the slow part.
struct ExportProgress: Sendable, Equatable {
    var stage: String = ""
    var typesDone: Int = 0
    var typesTotal: Int = 0
    var recordsWritten: Int = 0
    /// Bytes on disk so far, summed from the writers. The one number that
    /// proves the export is doing something on a type with millions of samples
    /// and no visible change in the type counter.
    var bytesWritten: Int64 = 0

    var fraction: Double {
        typesTotal == 0 ? 0 : Double(typesDone) / Double(typesTotal)
    }
}

struct ExportResult: Sendable {
    let directory: URL
    let files: [URL]
    let recordsWritten: Int
    let workoutsWritten: Int
    let bytes: Int64
    let duration: TimeInterval
    /// Types the store refused or had nothing for, so the UI can say which.
    let emptyTypes: [String]
}
