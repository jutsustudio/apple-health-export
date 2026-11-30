import Foundation
import HealthKit

/// Drives one export.
///
/// The shape of every loop here is the whole design: read a bounded page, hand
/// it to the writers, drop it, advance the anchor. Nothing accumulates, so a
/// store with ten years of samples costs the same memory as an empty one.
actor ExportEngine {
    private let reader = HealthStoreReader()
    private let anchors: AnchorStore
    private let root: URL

    init(anchors: AnchorStore = AnchorStore(), root: URL? = nil) {
        self.anchors = anchors
        self.root = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    func requestAuthorization(for plan: ExportPlan) async throws {
        try await reader.requestAuthorization(for: plan)
    }

    /// The writers of one run, seen as a single sink.
    private struct Sink {
        let writers: [any ExportWriter]

        func emit(_ events: [ExportEvent]) throws {
            guard !events.isEmpty else { return }
            for writer in writers {
                try writer.append(events)
            }
        }

        var bytes: Int64 { writers.reduce(0) { $0 + $1.bytesWritten } }
    }

    /// Progress, and the counters that end up in the result.
    private struct Tally {
        var progress = ExportProgress()
        var workouts = 0
        var emptyTypes: [String] = []
    }

    func run(plan: ExportPlan, progress: @Sendable (ExportProgress) -> Void) async throws -> ExportResult {
        let started = Date()
        let directory = root.appendingPathComponent(Self.directoryName(at: started), isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        if plan.scope == .full {
            anchors.reset()
        }

        let sink = Sink(writers: try Self.writers(for: plan, in: directory))
        var tally = Tally(progress: ExportProgress(stage: "Starting", typesTotal: plan.types.count + 1))

        // The XML writer needs the "Me" element before the first record, so
        // characteristics are read first rather than wherever they fit.
        if plan.includeCharacteristics {
            tally.progress.stage = "Reading the Me card"
            progress(tally.progress)
            try sink.emit(reader.characteristics().map(ExportEvent.characteristic))
        }

        if plan.includeCorrelations {
            try await readCorrelations(plan: plan, sink: sink, tally: &tally, progress: progress)
        }

        if plan.includeActivitySummaries {
            tally.progress.stage = "Reading activity rings"
            progress(tally.progress)
            let summaries = try await reader.activitySummaries(from: plan.startDate)
            try sink.emit(summaries.map(ExportEvent.activitySummary))
            tally.progress.recordsWritten += summaries.count
        }

        try await readSamples(plan: plan, sink: sink, tally: &tally, progress: progress)

        if plan.includeWorkouts {
            try await readWorkouts(plan: plan, sink: sink, tally: &tally, progress: progress)
        }
        tally.progress.typesDone += 1

        if plan.includeElectrocardiograms {
            try await readElectrocardiograms(plan: plan, sink: sink, tally: &tally, progress: progress)
        }

        tally.progress.stage = "Closing files"
        progress(tally.progress)
        for writer in sink.writers {
            try writer.finish()
        }
        anchors.save()

        var files = sink.writers.flatMap(\.files)
        files.append(try writeManifest(in: directory, plan: plan, tally: tally, started: started))

        return ExportResult(
            directory: directory,
            files: files.sorted { $0.path < $1.path },
            recordsWritten: tally.progress.recordsWritten,
            workoutsWritten: tally.workouts,
            bytes: sink.writers.reduce(0) { $0 + $1.bytesWritten },
            duration: Date().timeIntervalSince(started),
            emptyTypes: tally.emptyTypes
        )
    }

    // MARK: - Passes

    /// Correlations come before the per-type pass so the XML writer knows
    /// which samples it will nest and can skip writing them a second time.
    private func readCorrelations(
        plan: ExportPlan,
        sink: Sink,
        tally: inout Tally,
        progress: @Sendable (ExportProgress) -> Void
    ) async throws {
        tally.progress.stage = "Reading grouped measurements"
        progress(tally.progress)

        var nested: Set<UUID> = []
        for correlation in HealthTypeCatalog.correlations {
            let raw = "HKCorrelationTypeIdentifier" + correlation.name
            _ = try await drain(
                key: raw, plan: plan, limit: plan.batchSize,
                fetch: { anchor in
                    try? await reader.correlations(
                        forRaw: raw, anchor: anchor, limit: plan.batchSize, startDate: plan.startDate
                    )
                },
                onPage: { batch in
                    try sink.emit(batch.events)
                    for event in batch.events {
                        guard case .correlation(let record) = event else { continue }
                        nested.formUnion(record.members.map(\.uuid))
                    }
                    tally.progress.recordsWritten += batch.sampleCount
                }
            )
        }

        for writer in sink.writers {
            writer.exclude(nested)
        }
    }

    private func readSamples(
        plan: ExportPlan,
        sink: Sink,
        tally: inout Tally,
        progress: @Sendable (ExportProgress) -> Void
    ) async throws {
        for raw in plan.types.sorted() {
            try Task.checkCancellation()
            tally.progress.stage = Self.friendlyName(raw)
            progress(tally.progress)

            // A type the user withheld, or one this device never wrote.
            // Neither is a reason to lose the rest of the export.
            let read = try await drain(
                key: raw, plan: plan, limit: plan.batchSize,
                fetch: { anchor in
                    try? await reader.batch(
                        forRaw: raw, anchor: anchor, limit: plan.batchSize, startDate: plan.startDate
                    )
                },
                onPage: { batch in
                    try sink.emit(batch.events)
                    tally.progress.recordsWritten += batch.sampleCount
                    tally.progress.bytesWritten = sink.bytes
                    progress(tally.progress)
                }
            )
            if read == 0 {
                tally.emptyTypes.append(raw)
            }
            tally.progress.typesDone += 1
            progress(tally.progress)
        }
    }

    private func readWorkouts(
        plan: ExportPlan,
        sink: Sink,
        tally: inout Tally,
        progress: @Sendable (ExportProgress) -> Void
    ) async throws {
        tally.progress.stage = "Workouts"
        progress(tally.progress)

        // Routes mean an extra query per workout, so the page is smaller.
        let limit = max(plan.batchSize / 10, 100)
        _ = try await drain(
            key: "Workout", plan: plan, limit: limit,
            fetch: { anchor in
                try await reader.workouts(
                    anchor: anchor, limit: limit, startDate: plan.startDate, includeRoutes: plan.includeRoutes
                )
            },
            onPage: { batch in
                try sink.emit(batch.events)
                tally.workouts += batch.sampleCount
                progress(tally.progress)
            }
        )
    }

    /// Reads `key` page by page from its saved anchor until a short page, then
    /// saves the new anchor. A `nil` page stops this key quietly.
    /// Returns how many samples were read.
    private func drain(
        key: String,
        plan: ExportPlan,
        limit: Int,
        fetch: (HKQueryAnchor?) async throws -> HealthStoreReader.Batch?,
        onPage: (HealthStoreReader.Batch) throws -> Void
    ) async throws -> Int {
        var anchor = plan.scope == .incremental ? anchors.anchor(for: key) : nil
        var read = 0
        while true {
            try Task.checkCancellation()
            guard let batch = try await fetch(anchor) else { break }
            try onPage(batch)
            read += batch.sampleCount
            anchor = batch.anchor
            if batch.sampleCount < limit { break }
        }
        if let anchor {
            anchors.set(anchor, for: key)
        }
        return read
    }

    /// Thirty seconds at 512 Hz each: read and written one at a time so only a
    /// single trace is ever resident.
    private func readElectrocardiograms(
        plan: ExportPlan,
        sink: Sink,
        tally: inout Tally,
        progress: @Sendable (ExportProgress) -> Void
    ) async throws {
        tally.progress.stage = "Electrocardiograms"
        progress(tally.progress)

        let samples = (try? await reader.electrocardiogramSamples(from: plan.startDate)) ?? []
        for sample in samples {
            try Task.checkCancellation()
            guard let trace = try? await reader.trace(for: sample) else { continue }
            try sink.emit([.electrocardiogram(trace)])
            tally.progress.recordsWritten += 1
            progress(tally.progress)
        }
    }

    // MARK: - Output

    private static func writers(for plan: ExportPlan, in directory: URL) throws -> [any ExportWriter] {
        try plan.formats.sorted { $0.rawValue < $1.rawValue }.map { format -> any ExportWriter in
            switch format {
            case .ndjson: try NDJSONWriter(directory: directory)
            case .csv: try CSVWriter(directory: directory)
            case .xml: try AppleXMLWriter(directory: directory)
            case .sqlite: try SQLiteWriter(directory: directory)
            }
        }
    }

    /// A short note about what this folder is, so it still makes sense a year
    /// later on a disk somewhere.
    private func writeManifest(in directory: URL, plan: ExportPlan, tally: Tally, started: Date) throws -> URL {
        let dates = DateText()
        let formats = plan.formats.map(\.rawValue).sorted().map(JSONText.quoted)
        let empty = tally.emptyTypes.sorted().map(JSONText.quoted)
        let body = JSONText.object([
            ("app", JSONText.quoted("Health Export")),
            ("sdk", JSONText.quoted(HealthTypeCatalog.sdk)),
            ("exportedAt", JSONText.quoted(dates.isoString(started))),
            ("scope", JSONText.quoted(plan.scope.rawValue)),
            ("formats", "[" + formats.joined(separator: ",") + "]"),
            ("typesRequested", String(plan.types.count)),
            ("typesEmpty", "[" + empty.joined(separator: ",") + "]"),
            ("records", String(tally.progress.recordsWritten)),
            ("workouts", String(tally.workouts))
        ])
        let url = directory.appendingPathComponent("manifest.json")
        try (body + "\n").data(using: .utf8)?.write(to: url, options: .atomic)
        return url
    }

    static func directoryName(at date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "HealthExport-" + formatter.string(from: date)
    }

    /// "HKQuantityTypeIdentifierStepCount" -> "Step Count", for the progress line.
    static func friendlyName(_ raw: String) -> String {
        let name = raw
            .replacingOccurrences(of: "HKQuantityTypeIdentifier", with: "")
            .replacingOccurrences(of: "HKCategoryTypeIdentifier", with: "")
        var out = ""
        for character in name {
            if character.isUppercase, !out.isEmpty, out.last?.isUppercase == false {
                out.append(" ")
            }
            out.append(character)
        }
        return out
    }
}
