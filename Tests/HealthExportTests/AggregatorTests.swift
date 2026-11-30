import Foundation
import Testing
@testable import HealthExport

/// The two corrections that separate a daily table from a wrong one.
struct AggregatorTests {
    @Test func overlappingSleepRecordsCollapseIntoOneEpisode() {
        // A real night: the same episode written again and again, some records
        // byte-identical. Summed naively this is 49 hours of sleep.
        let start = Fixture.day
        var aggregator = DailyAggregator()
        for index in 0..<98 {
            aggregator.add(Fixture.sleep(
                stage: "AsleepDeep",
                start: start.addingTimeInterval(Double(index % 3) * 60),
                minutes: 30
            ))
        }

        let rows = aggregator.sleepRows()
        #expect(rows.count == 1)
        #expect(rows[0].episodes == 1)
        #expect(rows[0].minutes == 32)
    }

    @Test func separateNightsStaySeparateEpisodes() {
        var aggregator = DailyAggregator()
        aggregator.add(Fixture.sleep(stage: "AsleepCore", start: Fixture.day, minutes: 60))
        aggregator.add(Fixture.sleep(stage: "AsleepCore", start: Fixture.day.addingTimeInterval(7_200), minutes: 60))

        let rows = aggregator.sleepRows().filter { $0.stage == "Core" }
        #expect(rows.count == 1)
        #expect(rows[0].episodes == 2)
        #expect(rows[0].minutes == 120)
    }

    @Test func sleepBelongsToTheMorningItEndsOn() throws {
        let calendar = Calendar.current
        let lateEvening = try #require(calendar.date(bySettingHour: 23, minute: 30, second: 0, of: Fixture.day))
        var aggregator = DailyAggregator()
        aggregator.add(Fixture.sleep(stage: "AsleepREM", start: lateEvening, minutes: 450))

        let dates = DateText()
        #expect(aggregator.sleepRows()[0].date == dates.dayString(lateEvening.addingTimeInterval(450 * 60)))
        #expect(aggregator.sleepRows()[0].date != dates.dayString(lateEvening))
    }

    @Test func twoSourcesOfTheSameStepsDoNotAddUp() {
        var aggregator = DailyAggregator()
        for _ in 0..<10 {
            aggregator.add(Fixture.record(value: 100, source: "com.apple.health.iphone"))
        }
        for _ in 0..<10 {
            aggregator.add(Fixture.record(value: 150, source: "com.apple.health.watch"))
        }

        let row = aggregator.metricRows().first { $0.metric == "StepCount" }
        #expect(row?.sources == 2)
        // The watch saw 1500, the phone 1000: the fuller source wins outright
        // rather than the two being summed into 2500 steps that never happened.
        #expect(row?.accumulator.sum == 1_500)
    }

    @Test func twoSourcesOfHeartRateAreBothRealMeasurements() {
        var aggregator = DailyAggregator()
        aggregator.add(Fixture.record(type: "HKQuantityTypeIdentifierHeartRate", value: 60, unit: "count/min", source: "a"))
        aggregator.add(Fixture.record(type: "HKQuantityTypeIdentifierHeartRate", value: 80, unit: "count/min", source: "b"))

        let row = aggregator.metricRows().first { $0.metric == "HeartRate" }
        #expect(row?.accumulator.samples == 2)
        #expect(row?.accumulator.average == 70)
        #expect(row?.accumulator.min == 60)
        #expect(row?.accumulator.max == 80)
    }

    @Test func workoutsRollUpPerActivityPerDay() {
        var aggregator = DailyAggregator()
        aggregator.add(Fixture.workout(activity: "Running", minutes: 30))
        aggregator.add(Fixture.workout(activity: "Running", minutes: 20))
        aggregator.add(Fixture.workout(activity: "Cycling", minutes: 45))

        let rows = aggregator.workoutRows()
        #expect(rows.count == 2)
        let running = rows.first { $0.activity == "Running" }
        #expect(running?.sessions == 2)
        #expect(running?.minutes == 50)
        #expect(running?.distanceKm == 10)
    }

    @Test func stageNamesMatchTheDesktopImporter() {
        #expect(DailyAggregator.stage("AsleepDeep") == "Deep")
        #expect(DailyAggregator.stage("AsleepREM") == "REM")
        #expect(DailyAggregator.stage("AsleepUnspecified") == "Unspecified")
        #expect(DailyAggregator.stage("InBed") == "InBed")
        #expect(DailyAggregator.stage("Awake") == "Awake")
    }
}
