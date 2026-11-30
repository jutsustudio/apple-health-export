import Foundation

/// The layout Apple's own export uses, for tools already written against it.
///
/// Deliberately not a byte-for-byte clone: there is no inline DTD, because the
/// one Apple emits describes elements this app has no way to produce, and a
/// DTD that lies is worse than none. Element and attribute names match, which
/// is what parsers actually key on.
final class AppleXMLWriter: ExportWriter {
    static let format = ExportFormat.xml

    private let stream: FileStream
    private let dates = DateText()
    private var characteristics: [CharacteristicRecord] = []
    private var wroteMe = false
    /// Members of a correlation, which are nested inside it. The DTD has no
    /// way to say "this record also appears above", so writing both would make
    /// every blood-pressure reading count twice downstream.
    private var nested: Set<UUID> = []

    init(directory: URL) throws {
        stream = try FileStream(url: directory.appendingPathComponent("export.xml"))
        stream.write("""
        <?xml version="1.0" encoding="UTF-8"?>
        <!-- Written by Health Export. Element names follow Apple's Health export. -->
        <HealthData locale="\(Locale.current.identifier)">
         <ExportDate value="\(dates.appleString(Date()))"/>

        """)
    }

    func exclude(_ uuids: Set<UUID>) {
        nested.formUnion(uuids)
    }

    var files: [URL] { [stream.url] }
    var bytesWritten: Int64 { stream.bytesWritten }

    func append(_ events: [ExportEvent]) throws {
        for event in events {
            switch event {
            case .characteristic(let characteristic):
                characteristics.append(characteristic)

            case .record(let record):
                guard !nested.contains(record.uuid) else { continue }
                flushMe()
                write(record: record, indent: " ")

            case .correlation(let correlation):
                flushMe()
                write(correlation: correlation)

            case .workout(let workout):
                flushMe()
                write(workout: workout)

            case .activitySummary(let summary):
                flushMe()
                write(element: "ActivitySummary", [
                    ("dateComponents", NDJSONWriter.dayString(summary.date)),
                    ("activeEnergyBurned", String(summary.activeEnergy)),
                    ("activeEnergyBurnedGoal", String(summary.activeEnergyGoal)),
                    ("activeEnergyBurnedUnit", "kcal"),
                    ("appleExerciseTime", String(summary.exerciseMinutes)),
                    ("appleExerciseTimeGoal", String(summary.exerciseGoal)),
                    ("appleStandHours", String(summary.standHours)),
                    ("appleStandHoursGoal", String(summary.standGoal)),
                    ("appleMoveTime", summary.moveMinutes.map { String($0) }),
                    ("appleMoveTimeGoal", summary.moveGoal.map { String($0) }),
                ], children: [:])

            case .electrocardiogram:
                // The XML has no element for a voltage trace; Apple ships those
                // as loose CSV files beside the document, and so does the CSV
                // writer here.
                continue
            }
        }
    }

    func finish() throws {
        flushMe()
        stream.write("</HealthData>\n")
        stream.close()
    }

    /// `Me` has to precede the records, so it is held until the first one
    /// arrives. The engine reads characteristics first for exactly this reason.
    private func flushMe() {
        guard !wroteMe else { return }
        wroteMe = true
        let attributes = characteristics.map { ("HKCharacteristicTypeIdentifier" + $0.name, Optional($0.value)) }
        write(element: "Me", attributes, children: [:])
    }

    private func write(correlation: CorrelationRecord) {
        let attributes: [(String, String?)] = [
            ("type", correlation.type),
            ("sourceName", correlation.sourceName),
            ("device", correlation.device),
            ("startDate", dates.appleString(correlation.startDate)),
            ("endDate", dates.appleString(correlation.endDate))
        ]
        stream.write(open(element: "Correlation", attributes) + ">\n")
        for member in correlation.members {
            write(record: member, indent: "  ")
        }
        for (key, value) in correlation.metadata.sorted(by: { $0.key < $1.key }) {
            stream.write("  <MetadataEntry key=\"\(Self.escape(key))\" value=\"\(Self.escape(value))\"/>\n")
        }
        stream.write(" </Correlation>\n")
    }

    private func write(workout: WorkoutRecord) {
        var attributes: [(String, String?)] = [
            ("workoutActivityType", "HKWorkoutActivityType" + workout.activity),
            ("duration", String(workout.duration / 60)),
            ("durationUnit", "min"),
            ("sourceName", workout.sourceName),
            ("device", workout.device),
            ("startDate", dates.appleString(workout.startDate)),
            ("endDate", dates.appleString(workout.endDate)),
        ]
        if let distance = workout.distanceKm {
            attributes.append(("totalDistance", String(distance)))
            attributes.append(("totalDistanceUnit", "km"))
        }
        if let energy = workout.energyKcal {
            attributes.append(("totalEnergyBurned", String(energy)))
            attributes.append(("totalEnergyBurnedUnit", "kcal"))
        }
        write(element: "Workout", attributes, children: workout.metadata)
    }

    private func write(record: HealthRecord, indent: String) {
        let attributes: [(String, String?)] = [
            ("type", record.type),
            ("sourceName", record.sourceName),
            ("sourceVersion", record.sourceVersion),
            ("device", record.device),
            ("unit", record.unit),
            ("startDate", dates.appleString(record.startDate)),
            ("endDate", dates.appleString(record.endDate)),
            ("value", record.value.map { String($0) } ?? record.valueLabel.map { record.type + $0 }),
        ]
        write(element: "Record", attributes, children: record.metadata, indent: indent)
    }

    private func open(element: String, _ attributes: [(String, String?)], indent: String = " ") -> String {
        var line = indent + "<\(element)"
        for (key, value) in attributes {
            guard let value else { continue }
            line += " \(key)=\"\(Self.escape(value))\""
        }
        return line
    }

    private func write(
        element: String,
        _ attributes: [(String, String?)],
        children: [String: String],
        indent: String = " "
    ) {
        let line = open(element: element, attributes, indent: indent)
        if children.isEmpty {
            stream.write(line + "/>\n")
            return
        }
        stream.write(line + ">\n")
        for (key, value) in children.sorted(by: { $0.key < $1.key }) {
            stream.write(indent + " <MetadataEntry key=\"\(Self.escape(key))\" value=\"\(Self.escape(value))\"/>\n")
        }
        stream.write(indent + "</\(element)>\n")
    }

    static func escape(_ value: String) -> String {
        var out = ""
        out.reserveCapacity(value.count)
        for character in value {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            default: out.append(character)
            }
        }
        return out
    }
}
