import Foundation

/// Rolls the sample stream into the daily tables `healthkit-rs` produces, so
/// the database written on the phone is one anything already reading that
/// schema can open unchanged.
///
/// Two rules carry all the weight, and both were learned from real exports:
/// a cumulative metric written by several sources must not be summed across
/// them (the phone and the watch both count the same steps), and sleep records
/// overlap heavily (one night arrives as dozens of records, some identical).
struct DailyAggregator {
    /// Metrics where two sources describe the same activity rather than two
    /// different measurements. Mirrors the list in healthkit-rs.
    static let cumulative: Set<String> = [
        "StepCount", "DistanceWalkingRunning", "DistanceCycling", "DistanceSwimming",
        "DistanceDownhillSnowSports", "DistanceWheelchair", "ActiveEnergyBurned",
        "BasalEnergyBurned", "FlightsClimbed", "AppleExerciseTime", "AppleStandTime",
        "AppleMoveTime",
    ]

    struct Accumulator {
        var sum = 0.0
        var min = 0.0
        var max = 0.0
        /// How many samples went in — the `samples` column of `daily_metrics`.
        var samples = 0

        mutating func push(_ value: Double) {
            if samples == 0 {
                min = value
                max = value
            } else {
                min = Swift.min(min, value)
                max = Swift.max(max, value)
            }
            sum += value
            samples += 1
        }

        mutating func merge(_ other: Accumulator) {
            guard other.samples > 0 else { return }
            guard samples > 0 else {
                self = other
                return
            }
            sum += other.sum
            samples += other.samples
            min = Swift.min(min, other.min)
            max = Swift.max(max, other.max)
        }

        var average: Double { samples == 0 ? 0 : sum / Double(samples) }
    }

    struct MetricRow {
        let date: String
        let metric: String
        let unit: String?
        let accumulator: Accumulator
        let sources: Int
    }

    struct SleepRow {
        let date: String
        let stage: String
        let minutes: Double
        let episodes: Int
    }

    struct WorkoutRow {
        let date: String
        let activity: String
        var sessions: Int
        var minutes: Double
        var distanceKm: Double
        var energyKcal: Double
    }

    /// One source's contribution to one metric on one day.
    private struct SourceSlice {
        let source: String
        let unit: String?
        let accumulator: Accumulator
    }

    private struct MetricKey: Hashable {
        let date: String
        let metric: String
        let source: String
    }

    private struct SleepKey: Hashable {
        let date: String
        let stage: String
    }

    private struct WorkoutKey: Hashable {
        let date: String
        let activity: String
    }

    private let dates = DateText()
    private var metrics: [MetricKey: (unit: String?, accumulator: Accumulator)] = [:]
    private var sleep: [SleepKey: [(Double, Double)]] = [:]
    private var workouts: [WorkoutKey: WorkoutRow] = [:]
    private var summaries: [String: ActivitySummaryRecord] = [:]

    mutating func add(_ record: HealthRecord) {
        if record.type.hasPrefix("HKQuantityTypeIdentifier") {
            guard let value = record.value else { return }
            let key = MetricKey(
                date: dates.dayString(record.startDate),
                metric: String(record.type.dropFirst("HKQuantityTypeIdentifier".count)),
                source: record.sourceBundle
            )
            var entry = metrics[key] ?? (record.unit, Accumulator())
            entry.accumulator.push(value)
            metrics[key] = entry
            return
        }

        guard record.type == "HKCategoryTypeIdentifierSleepAnalysis",
              let label = record.valueLabel,
              record.endDate > record.startDate else { return }
        // The episode belongs to the wake-up date: sleep from 23:30 to 07:00
        // is one night, and it is the morning it belongs to.
        let key = SleepKey(date: dates.dayString(record.endDate), stage: Self.stage(label))
        sleep[key, default: []].append((record.startDate.timeIntervalSince1970, record.endDate.timeIntervalSince1970))
    }

    mutating func add(_ workout: WorkoutRecord) {
        let key = WorkoutKey(date: dates.dayString(workout.startDate), activity: workout.activity)
        var row = workouts[key] ?? WorkoutRow(
            date: key.date, activity: key.activity,
            sessions: 0, minutes: 0, distanceKm: 0, energyKcal: 0
        )
        row.sessions += 1
        row.minutes += workout.duration / 60
        row.distanceKm += workout.distanceKm ?? 0
        row.energyKcal += workout.energyKcal ?? 0
        workouts[key] = row
    }

    mutating func add(_ summary: ActivitySummaryRecord) {
        summaries[NDJSONWriter.dayString(summary.date)] = summary
    }

    // MARK: - Output

    func metricRows() -> [MetricRow] {
        var grouped: [String: [SourceSlice]] = [:]
        for (key, entry) in metrics {
            grouped[key.date + "\u{1}" + key.metric, default: []]
                .append(SourceSlice(source: key.source, unit: entry.unit, accumulator: entry.accumulator))
        }

        var rows: [MetricRow] = []
        rows.reserveCapacity(grouped.count)
        for (composite, parts) in grouped {
            let pieces = composite.split(separator: "\u{1}", maxSplits: 1)
            let date = String(pieces[0])
            let metric = String(pieces[1])

            if Self.cumulative.contains(metric), parts.count > 1 {
                // Both the phone and the watch counted the same walk. Summing
                // them doubles the day, so the fullest source wins outright.
                guard let best = parts.max(by: { $0.accumulator.sum < $1.accumulator.sum }) else { continue }
                rows.append(MetricRow(date: date, metric: metric, unit: best.unit,
                                      accumulator: best.accumulator, sources: parts.count))
                continue
            }

            var merged = Accumulator()
            for part in parts {
                merged.merge(part.accumulator)
            }
            rows.append(MetricRow(date: date, metric: metric, unit: parts.first?.unit,
                                  accumulator: merged, sources: parts.count))
        }
        return rows.sorted { ($0.date, $0.metric) < ($1.date, $1.metric) }
    }

    func sleepRows() -> [SleepRow] {
        sleep.map { key, intervals in
            let (minutes, episodes) = Self.merge(intervals)
            return SleepRow(date: key.date, stage: key.stage, minutes: minutes, episodes: episodes)
        }
        .sorted { ($0.date, $0.stage) < ($1.date, $1.stage) }
    }

    func workoutRows() -> [WorkoutRow] {
        workouts.values.sorted { ($0.date, $0.activity) < ($1.date, $1.activity) }
    }

    func summaryRows() -> [(String, ActivitySummaryRecord)] {
        summaries.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }

    // MARK: - Helpers

    /// Overlapping intervals collapse into one. A single night arrives as
    /// dozens of records, some byte-identical; summing their durations gives
    /// hundreds of hours in a day.
    static func merge(_ intervals: [(Double, Double)]) -> (minutes: Double, episodes: Int) {
        guard !intervals.isEmpty else { return (0, 0) }
        let sorted = intervals.sorted { $0.0 < $1.0 }
        var total = 0.0
        var episodes = 0
        var (currentStart, currentEnd) = sorted[0]
        for (start, end) in sorted.dropFirst() {
            if start <= currentEnd {
                currentEnd = Swift.max(currentEnd, end)
            } else {
                total += currentEnd - currentStart
                episodes += 1
                currentStart = start
                currentEnd = end
            }
        }
        total += currentEnd - currentStart
        episodes += 1
        return (total / 60, episodes)
    }

    static func stage(_ label: String) -> String {
        switch label {
        case "AsleepCore": "Core"
        case "AsleepDeep": "Deep"
        case "AsleepREM": "REM"
        case "AsleepUnspecified", "Asleep": "Unspecified"
        default: label
        }
    }
}
