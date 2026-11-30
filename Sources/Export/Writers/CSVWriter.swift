import Foundation

/// One file per type, with a header row.
///
/// Written for the spreadsheet, so metadata is folded into a single JSON
/// column rather than exploding the schema per type.
final class CSVWriter: ExportWriter {
    static let format = ExportFormat.csv

    private static let sampleHeader = "type,uuid,start,end,value,unit,categoryValue,valueLabel,sourceName,sourceBundle,sourceVersion,device,metadata"
    private static let correlationHeader = "type,uuid,start,end,sourceName,sourceBundle,device,members"
    private static let workoutHeader = "uuid,activity,start,end,durationMinutes,distanceKm,energyKcal,sourceName,sourceBundle,device,routePoints,metadata"
    private static let summaryHeader = "date,activeEnergyKcal,activeEnergyGoalKcal,exerciseMinutes,exerciseGoalMinutes,standHours,standGoalHours,moveMinutes,moveGoalMinutes"
    private static let ecgHeader = "uuid,start,end,classification,averageHeartRate,samplingFrequencyHz,sourceName,device,measurements"

    private let directory: URL
    private let dates = DateText()
    private var streams: [String: FileStream] = [:]

    init(directory: URL) throws {
        self.directory = directory.appendingPathComponent("csv", isDirectory: true)
        try FileManager.default.createDirectory(at: self.directory, withIntermediateDirectories: true)
    }

    var files: [URL] { streams.values.map(\.url).sorted { $0.path < $1.path } }
    var bytesWritten: Int64 { streams.values.reduce(0) { $0 + $1.bytesWritten } }

    func append(_ events: [ExportEvent]) throws {
        for event in events {
            switch event {
            case .record(let record):
                try row(record.type, header: Self.sampleHeader, [
                    record.type,
                    record.uuid.uuidString,
                    dates.isoString(record.startDate),
                    dates.isoString(record.endDate),
                    record.value.map { String($0) } ?? "",
                    record.unit ?? "",
                    record.categoryValue.map { String($0) } ?? "",
                    record.valueLabel ?? "",
                    record.sourceName,
                    record.sourceBundle,
                    record.sourceVersion ?? "",
                    record.device ?? "",
                    JSONText.dictionary(record.metadata) ?? "",
                ])

            case .correlation(let correlation):
                try row("Correlation", header: Self.correlationHeader, [
                    correlation.type,
                    correlation.uuid.uuidString,
                    dates.isoString(correlation.startDate),
                    dates.isoString(correlation.endDate),
                    correlation.sourceName,
                    correlation.sourceBundle,
                    correlation.device ?? "",
                    correlation.members.map(\.uuid.uuidString).joined(separator: " "),
                ])

            case .workout(let workout):
                try row("Workout", header: Self.workoutHeader, [
                    workout.uuid.uuidString,
                    workout.activity,
                    dates.isoString(workout.startDate),
                    dates.isoString(workout.endDate),
                    String(workout.duration / 60),
                    workout.distanceKm.map { String($0) } ?? "",
                    workout.energyKcal.map { String($0) } ?? "",
                    workout.sourceName,
                    workout.sourceBundle,
                    workout.device ?? "",
                    String(workout.route.count),
                    JSONText.dictionary(workout.metadata) ?? "",
                ])
                if !workout.route.isEmpty {
                    try route(workout)
                }

            case .activitySummary(let summary):
                try row("ActivitySummary", header: Self.summaryHeader, [
                    NDJSONWriter.dayString(summary.date),
                    String(summary.activeEnergy),
                    String(summary.activeEnergyGoal),
                    String(summary.exerciseMinutes),
                    String(summary.exerciseGoal),
                    String(summary.standHours),
                    String(summary.standGoal),
                    summary.moveMinutes.map { String($0) } ?? "",
                    summary.moveGoal.map { String($0) } ?? "",
                ])

            case .electrocardiogram(let ecg):
                try row("Electrocardiogram", header: Self.ecgHeader, [
                    ecg.uuid.uuidString,
                    dates.isoString(ecg.startDate),
                    dates.isoString(ecg.endDate),
                    ecg.classification,
                    ecg.averageHeartRate.map { String($0) } ?? "",
                    ecg.samplingFrequencyHz.map { String($0) } ?? "",
                    ecg.sourceName,
                    ecg.device ?? "",
                    String(ecg.voltages.count),
                ])
                try voltages(ecg)

            case .characteristic(let characteristic):
                try row("Characteristics", header: "name,value", [characteristic.name, characteristic.value])
            }
        }
    }

    func finish() throws {
        for stream in streams.values {
            stream.close()
        }
    }

    /// The trace itself goes to its own file, in the two-column shape Apple's
    /// loose `ecg_*.csv` files already use.
    private func voltages(_ ecg: ElectrocardiogramRecord) throws {
        let name = "ecg_\(dates.dayString(ecg.startDate))_\(ecg.uuid.uuidString.prefix(8))"
        let stream = try self.stream(named: name, header: "secondsSinceStart,microvolts")
        for (offset, microvolts) in ecg.voltages {
            stream.write("\(offset),\(microvolts)\n")
        }
    }

    private func route(_ workout: WorkoutRecord) throws {
        let name = "route_\(dates.dayString(workout.startDate))_\(workout.uuid.uuidString.prefix(8))"
        let stream = try self.stream(named: name, header: "timestamp,latitude,longitude,altitude,horizontalAccuracy,speed")
        for point in workout.route {
            stream.write("\(dates.isoString(point.timestamp)),\(point.latitude),\(point.longitude),\(point.altitude),\(point.horizontalAccuracy),\(point.speed)\n")
        }
    }

    private func row(_ name: String, header: String, _ fields: [String]) throws {
        try stream(named: name, header: header).write(fields.map(Self.escape).joined(separator: ",") + "\n")
    }

    private func stream(named name: String, header: String) throws -> FileStream {
        if let existing = streams[name] { return existing }
        let created = try FileStream(url: directory.appendingPathComponent("\(name).csv"))
        created.write(header + "\n")
        streams[name] = created
        return created
    }

    static func escape(_ field: String) -> String {
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) else {
            return field
        }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
