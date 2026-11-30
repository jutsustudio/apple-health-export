import Foundation

/// One file per type, one sample per line.
///
/// The format is chosen for the consumer rather than the producer: any line of
/// the output can be read without the ones around it, so a partial export is
/// still a usable export — which is exactly what Apple's single XML document
/// is not.
final class NDJSONWriter: ExportWriter {
    static let format = ExportFormat.ndjson

    private let directory: URL
    private let dates = DateText()
    private var streams: [String: FileStream] = [:]

    init(directory: URL) throws {
        self.directory = directory.appendingPathComponent("ndjson", isDirectory: true)
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    var files: [URL] { streams.values.map(\.url).sorted { $0.path < $1.path } }
    var bytesWritten: Int64 { streams.values.reduce(0) { $0 + $1.bytesWritten } }

    func append(_ events: [ExportEvent]) throws {
        for event in events {
            switch event {
            case .record(let record):
                try line(record.type, JSONText.object([
                    ("type", JSONText.quoted(record.type)),
                    ("uuid", JSONText.quoted(record.uuid.uuidString)),
                    ("start", JSONText.quoted(dates.isoString(record.startDate))),
                    ("end", JSONText.quoted(dates.isoString(record.endDate))),
                    ("value", JSONText.number(record.value)),
                    ("unit", record.unit.map(JSONText.quoted)),
                    ("categoryValue", record.categoryValue.map { String($0) }),
                    ("valueLabel", record.valueLabel.map(JSONText.quoted)),
                    ("sourceName", JSONText.quoted(record.sourceName)),
                    ("sourceBundle", JSONText.quoted(record.sourceBundle)),
                    ("sourceVersion", record.sourceVersion.map(JSONText.quoted)),
                    ("device", record.device.map(JSONText.quoted)),
                    ("metadata", JSONText.dictionary(record.metadata)),
                ]))

            case .correlation(let correlation):
                let members = correlation.members.map { JSONText.quoted($0.uuid.uuidString) }
                try line("Correlation", JSONText.object([
                    ("type", JSONText.quoted(correlation.type)),
                    ("uuid", JSONText.quoted(correlation.uuid.uuidString)),
                    ("start", JSONText.quoted(dates.isoString(correlation.startDate))),
                    ("end", JSONText.quoted(dates.isoString(correlation.endDate))),
                    ("sourceName", JSONText.quoted(correlation.sourceName)),
                    ("sourceBundle", JSONText.quoted(correlation.sourceBundle)),
                    ("device", correlation.device.map(JSONText.quoted)),
                    ("metadata", JSONText.dictionary(correlation.metadata)),
                    // The members are whole records in their own type files;
                    // what is stored here is only which ones belong together.
                    ("members", "[" + members.joined(separator: ",") + "]"),
                ]))

            case .workout(let workout):
                let route = workout.route.map { point in
                    JSONText.object([
                        ("t", JSONText.quoted(dates.isoString(point.timestamp))),
                        ("lat", JSONText.number(point.latitude)),
                        ("lon", JSONText.number(point.longitude)),
                        ("alt", JSONText.number(point.altitude)),
                        ("accuracy", JSONText.number(point.horizontalAccuracy)),
                        ("speed", JSONText.number(point.speed)),
                    ])
                }
                try line("Workout", JSONText.object([
                    ("uuid", JSONText.quoted(workout.uuid.uuidString)),
                    ("activity", JSONText.quoted(workout.activity)),
                    ("start", JSONText.quoted(dates.isoString(workout.startDate))),
                    ("end", JSONText.quoted(dates.isoString(workout.endDate))),
                    ("durationMinutes", JSONText.number(workout.duration / 60)),
                    ("distanceKm", JSONText.number(workout.distanceKm)),
                    ("energyKcal", JSONText.number(workout.energyKcal)),
                    ("sourceName", JSONText.quoted(workout.sourceName)),
                    ("sourceBundle", JSONText.quoted(workout.sourceBundle)),
                    ("device", workout.device.map(JSONText.quoted)),
                    ("metadata", JSONText.dictionary(workout.metadata)),
                    ("route", route.isEmpty ? nil : "[" + route.joined(separator: ",") + "]"),
                ]))

            case .activitySummary(let summary):
                try line("ActivitySummary", JSONText.object([
                    ("date", JSONText.quoted(Self.dayString(summary.date))),
                    ("activeEnergyKcal", JSONText.number(summary.activeEnergy)),
                    ("activeEnergyGoalKcal", JSONText.number(summary.activeEnergyGoal)),
                    ("exerciseMinutes", JSONText.number(summary.exerciseMinutes)),
                    ("exerciseGoalMinutes", JSONText.number(summary.exerciseGoal)),
                    ("standHours", JSONText.number(summary.standHours)),
                    ("standGoalHours", JSONText.number(summary.standGoal)),
                    ("moveMinutes", JSONText.number(summary.moveMinutes)),
                    ("moveGoalMinutes", JSONText.number(summary.moveGoal)),
                ]))

            case .electrocardiogram(let ecg):
                let trace = ecg.voltages.map { "[\($0.0),\($0.1)]" }
                try line("Electrocardiogram", JSONText.object([
                    ("uuid", JSONText.quoted(ecg.uuid.uuidString)),
                    ("start", JSONText.quoted(dates.isoString(ecg.startDate))),
                    ("end", JSONText.quoted(dates.isoString(ecg.endDate))),
                    ("classification", JSONText.quoted(ecg.classification)),
                    ("averageHeartRate", JSONText.number(ecg.averageHeartRate)),
                    ("samplingFrequencyHz", JSONText.number(ecg.samplingFrequencyHz)),
                    ("sourceName", JSONText.quoted(ecg.sourceName)),
                    ("device", ecg.device.map(JSONText.quoted)),
                    ("microvolts", "[" + trace.joined(separator: ",") + "]"),
                ]))

            case .characteristic(let characteristic):
                try line("Characteristics", JSONText.object([
                    ("name", JSONText.quoted(characteristic.name)),
                    ("value", JSONText.quoted(characteristic.value)),
                ]))
            }
        }
    }

    func finish() throws {
        for stream in streams.values {
            stream.close()
        }
    }

    private func line(_ name: String, _ json: String) throws {
        try stream(named: name).write(json + "\n")
    }

    private func stream(named name: String) throws -> FileStream {
        if let existing = streams[name] { return existing }
        let created = try FileStream(url: directory.appendingPathComponent("\(name).ndjson"))
        streams[name] = created
        return created
    }

    static func dayString(_ components: DateComponents) -> String {
        String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }
}
