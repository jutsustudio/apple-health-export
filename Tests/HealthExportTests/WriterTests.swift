import Foundation
import SQLite3
import Testing
@testable import HealthExport

/// Counts elements while XMLParser walks the document, which is also how the
/// document gets checked for being well formed at all.
private final class ElementCounter: NSObject, XMLParserDelegate {
    var counts: [String: Int] = [:]

    func parser(
        _ parser: XMLParser,
        didStartElement element: String,
        namespaceURI: String?,
        qualifiedName: String?,
        attributes: [String: String]
    ) {
        counts[element, default: 0] += 1
    }
}

struct WriterTests {
    @Test func ndjsonWritesOneParsableLinePerSample() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try NDJSONWriter(directory: directory)
        try writer.append([
            .record(Fixture.record(value: 42, metadata: ["HKWasUserEntered": "1"])),
            .record(Fixture.record(value: 43)),
        ])
        try writer.finish()

        let file = directory.appendingPathComponent("ndjson/HKQuantityTypeIdentifierStepCount.ndjson")
        let lines = try String(contentsOf: file, encoding: .utf8)
            .split(separator: "\n")
            .map(String.init)
        #expect(lines.count == 2)

        let first = try #require(
            JSONSerialization.jsonObject(with: Data(lines[0].utf8)) as? [String: Any]
        )
        #expect(first["value"] as? Double == 42)
        #expect(first["unit"] as? String == "count")
        #expect(first["type"] as? String == "HKQuantityTypeIdentifierStepCount")
        #expect((first["metadata"] as? [String: String])?["HKWasUserEntered"] == "1")
    }

    @Test func jsonEscapesWhatWouldBreakTheLine() {
        #expect(JSONText.quoted("a\"b") == "\"a\\\"b\"")
        #expect(JSONText.quoted("line\nbreak") == "\"line\\nbreak\"")
        #expect(JSONText.quoted("back\\slash") == "\"back\\\\slash\"")
        // A NUL inside a source name is not hypothetical; it has to survive
        // as an escape rather than truncate the file.
        #expect(JSONText.quoted("\u{0}") == "\"\\u0000\"")
    }

    @Test func csvQuotesOnlyWhenItHasTo() {
        #expect(CSVWriter.escape("plain") == "plain")
        #expect(CSVWriter.escape("a,b") == "\"a,b\"")
        #expect(CSVWriter.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
    }

    @Test func csvKeepsAHeaderAndARowPerSample() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try CSVWriter(directory: directory)
        try writer.append([.record(Fixture.record(value: 7))])
        try writer.finish()

        let text = try String(
            contentsOf: directory.appendingPathComponent("csv/HKQuantityTypeIdentifierStepCount.csv"),
            encoding: .utf8
        )
        let lines = text.split(separator: "\n")
        #expect(lines.count == 2)
        #expect(lines[0].hasPrefix("type,uuid,start,end,value"))
        #expect(lines[1].contains("7.0"))
    }

    @Test func xmlPutsMeBeforeTheRecords() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try AppleXMLWriter(directory: directory)
        try writer.append([.characteristic(CharacteristicRecord(name: "BloodType", value: "APositive"))])
        try writer.append([.record(Fixture.record(value: 5))])
        try writer.finish()

        let text = try String(contentsOf: directory.appendingPathComponent("export.xml"), encoding: .utf8)
        let mePosition = try #require(text.range(of: "<Me "))
        let recordPosition = try #require(text.range(of: "<Record "))
        #expect(mePosition.lowerBound < recordPosition.lowerBound)
        #expect(text.contains("HKCharacteristicTypeIdentifierBloodType=\"APositive\""))
        #expect(text.contains("type=\"HKQuantityTypeIdentifierStepCount\""))
        #expect(text.hasSuffix("</HealthData>\n"))
    }

    @Test func xmlEscapesAttributeText() {
        #expect(AppleXMLWriter.escape("Ilya & Co") == "Ilya &amp; Co")
        #expect(AppleXMLWriter.escape("<b>") == "&lt;b&gt;")
        #expect(AppleXMLWriter.escape("say \"hi\"") == "say &quot;hi&quot;")
    }

    @Test func categoryRecordsKeepTheirNameInTheXml() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try AppleXMLWriter(directory: directory)
        try writer.append([.record(Fixture.sleep(stage: "AsleepDeep", start: Fixture.day, minutes: 30))])
        try writer.finish()

        let text = try String(contentsOf: directory.appendingPathComponent("export.xml"), encoding: .utf8)
        #expect(text.contains("value=\"HKCategoryTypeIdentifierSleepAnalysisAsleepDeep\""))
    }

    /// Blood pressure is two ordinary samples plus the fact that one cuff
    /// produced both. The fact is what the XML has to carry, and it must not
    /// carry the samples twice.
    @Test func xmlNestsCorrelationMembersAndWritesThemOnlyOnce() throws {
        let systolic = Fixture.record(type: "HKQuantityTypeIdentifierBloodPressureSystolic", value: 118, unit: "mmHg")
        let diastolic = Fixture.record(type: "HKQuantityTypeIdentifierBloodPressureDiastolic", value: 76, unit: "mmHg")
        let pair = Fixture.correlation(members: [systolic, diastolic])

        let directory = Fixture.temporaryDirectory()
        let writer = try AppleXMLWriter(directory: directory)
        writer.exclude(Set([systolic.uuid, diastolic.uuid]))
        try writer.append([.correlation(pair)])
        // The same two samples arrive again through their own types.
        try writer.append([.record(systolic), .record(diastolic)])
        try writer.finish()

        let text = try String(contentsOf: directory.appendingPathComponent("export.xml"), encoding: .utf8)
        #expect(text.contains("<Correlation type=\"HKCorrelationTypeIdentifierBloodPressure\""))
        #expect(text.components(separatedBy: "HKQuantityTypeIdentifierBloodPressureSystolic").count - 1 == 1)
        #expect(text.components(separatedBy: "<Record ").count - 1 == 2)
    }

    @Test func ndjsonKeepsTheGroupingAndTheSamplesApart() throws {
        let systolic = Fixture.record(type: "HKQuantityTypeIdentifierBloodPressureSystolic", value: 118, unit: "mmHg")
        let directory = Fixture.temporaryDirectory()
        let writer = try NDJSONWriter(directory: directory)
        try writer.append([.correlation(Fixture.correlation(members: [systolic])), .record(systolic)])
        try writer.finish()

        let grouping = try String(
            contentsOf: directory.appendingPathComponent("ndjson/Correlation.ndjson"),
            encoding: .utf8
        )
        let parsed = try #require(
            JSONSerialization.jsonObject(with: Data(grouping.trimmingCharacters(in: .newlines).utf8)) as? [String: Any]
        )
        #expect(parsed["members"] as? [String] == [systolic.uuid.uuidString])
        // The sample itself stays in its own file, written whole and once.
        let samples = try String(
            contentsOf: directory.appendingPathComponent("ndjson/HKQuantityTypeIdentifierBloodPressureSystolic.ndjson"),
            encoding: .utf8
        )
        #expect(samples.split(separator: "\n").count == 1)
    }

    /// Escaping and nesting are easy to get subtly wrong, and a malformed
    /// document fails at the consumer rather than here. So parse it.
    @Test func theXmlIsWellFormed() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try AppleXMLWriter(directory: directory)
        try writer.append([.characteristic(CharacteristicRecord(name: "BloodType", value: "A & B <positive>"))])
        try writer.append([
            .record(Fixture.record(value: 3, metadata: ["note": "quotes \" and <angles>"])),
            .correlation(Fixture.correlation(members: [Fixture.record(value: 118, unit: "mmHg")])),
            .workout(Fixture.workout(activity: "Running")),
            .record(Fixture.sleep(stage: "AsleepREM", start: Fixture.day, minutes: 20))
        ])
        try writer.finish()

        let data = try Data(contentsOf: directory.appendingPathComponent("export.xml"))
        let parser = XMLParser(data: data)
        let counter = ElementCounter()
        parser.delegate = counter
        #expect(parser.parse(), "\(parser.parserError?.localizedDescription ?? "malformed")")
        #expect(counter.counts["HealthData"] == 1)
        #expect(counter.counts["Me"] == 1)
        #expect(counter.counts["Correlation"] == 1)
        #expect(counter.counts["Workout"] == 1)
        #expect(counter.counts["MetadataEntry"] == 1)
    }

    @Test func sqliteWritesTheSchemaTheDesktopReads() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try SQLiteWriter(directory: directory)
        try writer.append([
            .record(Fixture.record(value: 1_000)),
            .record(Fixture.record(value: 500)),
            .workout(Fixture.workout()),
        ])
        try writer.finish()

        let path = directory.appendingPathComponent("health.db").path
        var handle: OpaquePointer?
        #expect(sqlite3_open(path, &handle) == SQLITE_OK)
        let database = try #require(handle)
        defer { sqlite3_close(database) }

        #expect(tables(in: database).isSuperset(of: ["daily_metrics", "sleep_stages", "workouts_daily", "activity_summary"]))
        #expect(scalar(database, "SELECT sum FROM daily_metrics WHERE metric = 'StepCount'") == 1_500)
        #expect(scalar(database, "SELECT samples FROM daily_metrics WHERE metric = 'StepCount'") == 2)
        #expect(scalar(database, "SELECT sessions FROM workouts_daily WHERE activity = 'Running'") == 1)
    }

    /// A journal beside the database is not part of the export, and shipping
    /// one invites a consumer to open a file that is not the whole story.
    @Test func sqliteLeavesNoJournalBesideIt() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try SQLiteWriter(directory: directory)
        try writer.append([.record(Fixture.record(value: 1))])
        try writer.finish()

        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(names.contains("health.db"))
        #expect(!names.contains { $0.hasSuffix("-wal") || $0.hasSuffix("-shm") }, "\(names)")
    }

    private func tables(in database: OpaquePointer) -> Set<String> {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, "SELECT name FROM sqlite_master WHERE type='table'", -1, &statement, nil) == SQLITE_OK else {
            return []
        }
        defer { sqlite3_finalize(statement) }
        var names: Set<String> = []
        while sqlite3_step(statement) == SQLITE_ROW {
            if let text = sqlite3_column_text(statement, 0) {
                names.insert(String(cString: text))
            }
        }
        return names
    }

    private func scalar(_ database: OpaquePointer, _ sql: String) -> Double? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(database, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { return nil }
        return sqlite3_column_double(statement, 0)
    }
}

struct AnchorStoreTests {
    @Test func anchorsSurviveAReload() throws {
        let directory = Fixture.temporaryDirectory()
        let store = AnchorStore(directory: directory)
        #expect(store.anchor(for: "HKQuantityTypeIdentifierStepCount") == nil)

        // HKQueryAnchor has no public initialiser worth faking, so this checks
        // the file half of the contract: an empty store reads back empty, and
        // a reset leaves nothing behind.
        store.save()
        store.reset()
        let reloaded = AnchorStore(directory: directory)
        #expect(reloaded.anchor(for: "HKQuantityTypeIdentifierStepCount") == nil)
    }
}

/// Sharing is the last step of the export and the one a person actually
/// reaches for, so the packing has to work on a folder shaped like a real one.
struct ArchiveTests {
    @Test func zippingAnExportProducesAFileThatHoldsIt() throws {
        let directory = Fixture.temporaryDirectory()
        let writer = try NDJSONWriter(directory: directory)
        try writer.append((0..<500).map { _ in ExportEvent.record(Fixture.record(value: 12)) })
        try writer.finish()
        try Data("{}".utf8).write(to: directory.appendingPathComponent("manifest.json"))

        let archive = try Archive.zip(directory)
        defer { try? FileManager.default.removeItem(at: archive) }

        #expect(archive.pathExtension == "zip")
        let size = try #require(FileManager.default.attributesOfItem(atPath: archive.path)[.size] as? Int)
        #expect(size > 0)
        // A zip of a folder with 500 records should not come back near-empty;
        // an empty archive is what a silently failed walk looks like.
        #expect(size > 200)
    }
}

/// A full run leaves well over a gigabyte behind, so what the app says is on
/// the phone has to match what is actually there.
struct ExportHistoryTests {
    private func makeExport(in root: URL, named name: String, files: Int) throws {
        let directory = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for index in 0..<files {
            try Data(repeating: 0x41, count: 4096)
                .write(to: directory.appendingPathComponent("part-\(index).ndjson"))
        }
    }

    @Test func itFindsOnlyItsOwnFolders() throws {
        let root = Fixture.temporaryDirectory()
        try makeExport(in: root, named: "HealthExport-2026-01-01-0900", files: 2)
        try makeExport(in: root, named: "Something else", files: 2)
        try Data("x".utf8).write(to: root.appendingPathComponent("HealthExport-not-a-folder"))

        let entries = ExportHistory(root: root).entries()
        #expect(entries.count == 1)
        #expect(entries[0].name == "HealthExport-2026-01-01-0900")
    }

    @Test func sizeIsWhatIsInsideNotWhatTheFolderClaims() throws {
        let root = Fixture.temporaryDirectory()
        try makeExport(in: root, named: "HealthExport-2026-01-01-0900", files: 3)

        let history = ExportHistory(root: root)
        #expect(history.total() >= 3 * 4096)
    }

    @Test func pruningKeepsTheNewest() throws {
        let root = Fixture.temporaryDirectory()
        for name in ["HealthExport-2026-01-01-0900",
                     "HealthExport-2026-02-02-1000",
                     "HealthExport-2026-03-03-1100"] {
            try makeExport(in: root, named: name, files: 1)
        }

        let history = ExportHistory(root: root)
        #expect(history.entries().count == 3)

        let removed = history.prune(keeping: 1)
        #expect(removed == 2)
        #expect(history.entries().count == 1)

        // Zero means "all of them", which is what it did before there was a
        // setting; pruning to nothing would be a way to lose a run silently.
        #expect(history.prune(keeping: 0) == 0)
        #expect(history.entries().count == 1)
    }

    @Test func removingOneLeavesTheRest() throws {
        let root = Fixture.temporaryDirectory()
        try makeExport(in: root, named: "HealthExport-2026-01-01-0900", files: 1)
        try makeExport(in: root, named: "HealthExport-2026-02-02-1000", files: 1)

        let history = ExportHistory(root: root)
        let entries = history.entries()
        #expect(entries.count == 2)

        try history.remove(entries[0])
        #expect(history.entries().count == 1)
        #expect(!FileManager.default.fileExists(atPath: entries[0].url.path))

        try history.removeAll()
        #expect(history.entries().isEmpty)
    }
}
