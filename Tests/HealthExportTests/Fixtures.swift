import Foundation
@testable import HealthExport

enum Fixture {
    static let day = Date(timeIntervalSince1970: 1_772_000_000)

    static func record(
        type: String = "HKQuantityTypeIdentifierStepCount",
        value: Double? = 100,
        unit: String? = "count",
        start: Date = day,
        end: Date = day.addingTimeInterval(60),
        source: String = "com.apple.health.iphone",
        categoryValue: Int? = nil,
        valueLabel: String? = nil,
        metadata: [String: String] = [:]
    ) -> HealthRecord {
        HealthRecord(
            type: type,
            uuid: UUID(),
            startDate: start,
            endDate: end,
            value: value,
            unit: unit,
            categoryValue: categoryValue,
            valueLabel: valueLabel,
            sourceName: "Fixture",
            sourceBundle: source,
            sourceVersion: "1.0",
            device: nil,
            metadata: metadata
        )
    }

    static func sleep(stage: String, start: Date, minutes: Double, source: String = "com.apple.health.watch") -> HealthRecord {
        record(
            type: "HKCategoryTypeIdentifierSleepAnalysis",
            value: nil,
            unit: nil,
            start: start,
            end: start.addingTimeInterval(minutes * 60),
            source: source,
            categoryValue: 4,
            valueLabel: stage
        )
    }

    static func correlation(members: [HealthRecord]) -> CorrelationRecord {
        CorrelationRecord(
            uuid: UUID(),
            type: "HKCorrelationTypeIdentifierBloodPressure",
            startDate: day,
            endDate: day,
            sourceName: "Fixture",
            sourceBundle: "com.apple.health",
            device: nil,
            metadata: [:],
            members: members
        )
    }

    static func workout(activity: String = "Running", start: Date = day, minutes: Double = 30) -> WorkoutRecord {
        WorkoutRecord(
            uuid: UUID(),
            activity: activity,
            startDate: start,
            endDate: start.addingTimeInterval(minutes * 60),
            duration: minutes * 60,
            distanceKm: 5,
            energyKcal: 300,
            sourceName: "Fixture",
            sourceBundle: "com.apple.workout",
            device: nil,
            metadata: [:],
            route: []
        )
    }

    static func temporaryDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("healthkit-export-tests-" + UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
