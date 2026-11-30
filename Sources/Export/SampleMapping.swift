import Foundation
import HealthKit

extension HealthStoreReader {
    static func record(_ sample: HKQuantitySample, unit: HKUnit) -> HealthRecord {
        // A sample can only be read in a unit its type is compatible with;
        // an incompatible one traps rather than throws, so the header's unit
        // is checked once at startup by HealthTypeCatalogTests.
        HealthRecord(
            type: sample.quantityType.identifier,
            uuid: sample.uuid,
            startDate: sample.startDate,
            endDate: sample.endDate,
            value: sample.quantity.doubleValue(for: unit),
            unit: unit.unitString,
            categoryValue: nil,
            valueLabel: nil,
            sourceName: sample.sourceRevision.source.name,
            sourceBundle: sample.sourceRevision.source.bundleIdentifier,
            sourceVersion: sample.sourceRevision.version,
            device: describe(sample.device),
            metadata: stringify(sample.metadata)
        )
    }

    static func record(_ sample: HKCategorySample, valueEnum: String?) -> HealthRecord {
        HealthRecord(
            type: sample.categoryType.identifier,
            uuid: sample.uuid,
            startDate: sample.startDate,
            endDate: sample.endDate,
            value: nil,
            unit: nil,
            categoryValue: sample.value,
            valueLabel: HealthTypeCatalog.label(sample.value, in: valueEnum),
            sourceName: sample.sourceRevision.source.name,
            sourceBundle: sample.sourceRevision.source.bundleIdentifier,
            sourceVersion: sample.sourceRevision.version,
            device: describe(sample.device),
            metadata: stringify(sample.metadata)
        )
    }

    static func record(_ correlation: HKCorrelation) -> CorrelationRecord {
        var members: [HealthRecord] = []
        members.reserveCapacity(correlation.objects.count)
        for object in correlation.objects {
            if let quantity = object as? HKQuantitySample {
                let raw = quantity.quantityType.identifier
                let entry = HealthTypeCatalog.quantities.first { $0.rawIdentifier == raw }
                members.append(record(quantity, unit: HKUnit(from: entry?.unit ?? "count")))
            } else if let category = object as? HKCategorySample {
                let raw = category.categoryType.identifier
                let entry = HealthTypeCatalog.categories.first { $0.rawIdentifier == raw }
                members.append(record(category, valueEnum: entry?.valueEnum))
            }
        }
        return CorrelationRecord(
            uuid: correlation.uuid,
            type: correlation.correlationType.identifier,
            startDate: correlation.startDate,
            endDate: correlation.endDate,
            sourceName: correlation.sourceRevision.source.name,
            sourceBundle: correlation.sourceRevision.source.bundleIdentifier,
            device: describe(correlation.device),
            metadata: stringify(correlation.metadata),
            members: members.sorted { $0.type < $1.type }
        )
    }

    static func record(_ workout: HKWorkout, route: [RoutePoint]) -> WorkoutRecord {
        let distance = workout.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()
            ?? workout.statistics(for: HKQuantityType(.distanceCycling))?.sumQuantity()
            ?? workout.statistics(for: HKQuantityType(.distanceSwimming))?.sumQuantity()
        let energy = workout.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()
        let activity = HealthTypeCatalog.label(Int(workout.workoutActivityType.rawValue), in: "HKWorkoutActivityType")
        return WorkoutRecord(
            uuid: workout.uuid,
            activity: activity ?? "Unknown(\(workout.workoutActivityType.rawValue))",
            startDate: workout.startDate,
            endDate: workout.endDate,
            duration: workout.duration,
            distanceKm: distance.map { $0.doubleValue(for: .meterUnit(with: .kilo)) },
            energyKcal: energy.map { $0.doubleValue(for: .kilocalorie()) },
            sourceName: workout.sourceRevision.source.name,
            sourceBundle: workout.sourceRevision.source.bundleIdentifier,
            device: describe(workout.device),
            metadata: stringify(workout.metadata),
            route: route
        )
    }

    static func record(_ summary: HKActivitySummary) -> ActivitySummaryRecord {
        let minutes = HKUnit.minute()
        let kcal = HKUnit.kilocalorie()
        let count = HKUnit.count()
        return ActivitySummaryRecord(
            date: summary.dateComponents(for: Calendar.current),
            activeEnergy: summary.activeEnergyBurned.doubleValue(for: kcal),
            activeEnergyGoal: summary.activeEnergyBurnedGoal.doubleValue(for: kcal),
            exerciseMinutes: summary.appleExerciseTime.doubleValue(for: minutes),
            exerciseGoal: (summary.exerciseTimeGoal ?? summary.appleExerciseTimeGoal).doubleValue(for: minutes),
            standHours: summary.appleStandHours.doubleValue(for: count),
            standGoal: (summary.standHoursGoal ?? summary.appleStandHoursGoal).doubleValue(for: count),
            moveMinutes: summary.appleMoveTime.doubleValue(for: minutes),
            moveGoal: summary.appleMoveTimeGoal.doubleValue(for: minutes)
        )
    }

    static func record(_ ecg: HKElectrocardiogram, voltages: [(Double, Double)]) -> ElectrocardiogramRecord {
        ElectrocardiogramRecord(
            uuid: ecg.uuid,
            startDate: ecg.startDate,
            endDate: ecg.endDate,
            classification: HealthTypeCatalog.label(ecg.classification.rawValue, in: "HKElectrocardiogramClassification")
                ?? "NotSet",
            averageHeartRate: ecg.averageHeartRate?.doubleValue(for: HKUnit.count().unitDivided(by: .minute())),
            samplingFrequencyHz: ecg.samplingFrequency?.doubleValue(for: .hertz()),
            sourceName: ecg.sourceRevision.source.name,
            device: describe(ecg.device),
            voltages: voltages
        )
    }

    /// Apple's XML writes the device as one flat string; keeping the same shape
    /// means an exported file can be diffed against the official one.
    static func describe(_ device: HKDevice?) -> String? {
        guard let device else { return nil }
        let fields: [(String, String?)] = [
            ("name", device.name),
            ("manufacturer", device.manufacturer),
            ("model", device.model),
            ("hardware", device.hardwareVersion),
            ("software", device.softwareVersion),
        ]
        let present = fields.compactMap { key, value in value.map { "\(key):\($0)" } }
        return present.isEmpty ? nil : present.joined(separator: ", ")
    }

    static func stringify(_ metadata: [String: Any]?) -> [String: String] {
        guard let metadata else { return [:] }
        var out: [String: String] = [:]
        out.reserveCapacity(metadata.count)
        for (key, value) in metadata {
            switch value {
            case let quantity as HKQuantity:
                out[key] = quantity.description
            case let date as Date:
                out[key] = ISO8601DateFormatter().string(from: date)
            case let number as NSNumber:
                out[key] = number.stringValue
            default:
                out[key] = String(describing: value)
            }
        }
        return out
    }
}
