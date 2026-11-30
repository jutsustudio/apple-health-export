import CoreLocation
import Foundation
import HealthKit

enum HealthStoreError: LocalizedError {
    case unavailable
    case unknownType(String)

    var errorDescription: String? {
        switch self {
        case .unavailable: "Health data is not available on this device."
        case .unknownType(let identifier): "This SDK has no type named \(identifier)."
        }
    }
}

/// Reads HealthKit in bounded pieces.
///
/// Everything here returns one batch and lets the caller decide what to do
/// with it. That is the whole difference from Apple's own exporter, which
/// builds a single document in memory and gets killed by the watchdog around
/// 850 MB — the size at which the export.xml in this repository's fixtures
/// stops mid-element.
struct HealthStoreReader: Sendable {
    let store = HKHealthStore()

    struct Batch: Sendable {
        let events: [ExportEvent]
        let anchor: HKQueryAnchor
        /// Samples HealthKit returned, before mapping. A short batch means the
        /// type is exhausted.
        let sampleCount: Int
    }

    // MARK: - Authorization

    /// The full read set for a plan. Requesting everything at once means one
    /// permission sheet rather than a hundred.
    static func readTypes(for plan: ExportPlan) -> Set<HKObjectType> {
        var types: Set<HKObjectType> = []
        for raw in plan.types {
            if let type = objectType(forRaw: raw) {
                types.insert(type)
            }
        }
        // Correlation types are deliberately absent. HealthKit refuses to be
        // asked about them — "Authorization to read the following types is
        // disallowed: HKCorrelationTypeIdentifierBloodPressure,
        // HKCorrelationTypeIdentifierFood" — and refuses by raising an
        // Objective-C exception, which takes the process with it. Their
        // members are ordinary quantity types and are already in the plan, so
        // authorising those is what makes the correlation readable.
        let extras: [(Bool, [HKObjectType])] = [
            (plan.includeWorkouts, [HKObjectType.workoutType()]),
            (plan.includeRoutes, [HKSeriesType.workoutRoute()]),
            (plan.includeActivitySummaries, [HKObjectType.activitySummaryType()]),
            (plan.includeElectrocardiograms, [HKObjectType.electrocardiogramType()]),
            (plan.includeCharacteristics, characteristicTypes())
        ]
        for (wanted, group) in extras where wanted {
            types.formUnion(group)
        }
        return types
    }

    private static func characteristicTypes() -> [HKObjectType] {
        HealthTypeCatalog.characteristics.compactMap {
            let identifier = HKCharacteristicTypeIdentifier(rawValue: "HKCharacteristicTypeIdentifier" + $0.name)
            return HKObjectType.characteristicType(forIdentifier: identifier)
        }
    }

    static func objectType(forRaw raw: String) -> HKSampleType? {
        if raw.hasPrefix("HKQuantityTypeIdentifier") {
            return HKObjectType.quantityType(forIdentifier: HKQuantityTypeIdentifier(rawValue: raw))
        }
        if raw.hasPrefix("HKCategoryTypeIdentifier") {
            return HKObjectType.categoryType(forIdentifier: HKCategoryTypeIdentifier(rawValue: raw))
        }
        return nil
    }

    func requestAuthorization(for plan: ExportPlan) async throws {
        guard HKHealthStore.isHealthDataAvailable() else { throw HealthStoreError.unavailable }
        try await store.requestAuthorization(toShare: [], read: Self.readTypes(for: plan))
    }

    // MARK: - Samples

    /// One anchored page of a quantity or category type.
    ///
    /// HealthKit answers "what changed since this anchor", so a repeat export
    /// costs only the new samples, and deletions arrive as well — something the
    /// XML export cannot represent at all.
    func batch(
        forRaw raw: String,
        anchor: HKQueryAnchor?,
        limit: Int,
        startDate: Date?
    ) async throws -> Batch {
        guard let sampleType = Self.objectType(forRaw: raw) else {
            throw HealthStoreError.unknownType(raw)
        }
        let datePredicate = startDate.map {
            HKQuery.predicateForSamples(withStart: $0, end: nil, options: .strictStartDate)
        }

        if let quantityType = sampleType as? HKQuantityType {
            let entry = HealthTypeCatalog.quantities.first { $0.rawIdentifier == raw }
            let unit = HKUnit(from: entry?.unit ?? "count")
            let descriptor = HKAnchoredObjectQueryDescriptor(
                predicates: [.quantitySample(type: quantityType, predicate: datePredicate)],
                anchor: anchor,
                limit: limit
            )
            let result = try await descriptor.result(for: store)
            let events = result.addedSamples.map {
                ExportEvent.record(Self.record($0, unit: unit))
            }
            return Batch(events: events, anchor: result.newAnchor, sampleCount: result.addedSamples.count)
        }

        guard let categoryType = sampleType as? HKCategoryType else {
            throw HealthStoreError.unknownType(raw)
        }
        let entry = HealthTypeCatalog.categories.first { $0.rawIdentifier == raw }
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.categorySample(type: categoryType, predicate: datePredicate)],
            anchor: anchor,
            limit: limit
        )
        let result = try await descriptor.result(for: store)
        let events = result.addedSamples.map {
            ExportEvent.record(Self.record($0, valueEnum: entry?.valueEnum))
        }
        return Batch(events: events, anchor: result.newAnchor, sampleCount: result.addedSamples.count)
    }

    // MARK: - Correlations

    /// One page of correlations, with their members resolved.
    ///
    /// The members also arrive through their own types; what only lives here
    /// is the fact that they were measured together.
    func correlations(
        forRaw raw: String,
        anchor: HKQueryAnchor?,
        limit: Int,
        startDate: Date?
    ) async throws -> Batch {
        let identifier = HKCorrelationTypeIdentifier(rawValue: raw)
        guard let correlationType = HKObjectType.correlationType(forIdentifier: identifier) else {
            throw HealthStoreError.unknownType(raw)
        }
        let datePredicate = startDate.map {
            HKQuery.predicateForSamples(withStart: $0, end: nil, options: .strictStartDate)
        }
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.correlation(type: correlationType, predicate: datePredicate)],
            anchor: anchor,
            limit: limit
        )
        let result = try await descriptor.result(for: store)
        let events = result.addedSamples.map { ExportEvent.correlation(Self.record($0)) }
        return Batch(events: events, anchor: result.newAnchor, sampleCount: result.addedSamples.count)
    }

    // MARK: - Workouts

    func workouts(anchor: HKQueryAnchor?, limit: Int, startDate: Date?, includeRoutes: Bool) async throws -> Batch {
        let datePredicate = startDate.map {
            HKQuery.predicateForSamples(withStart: $0, end: nil, options: .strictStartDate)
        }
        let descriptor = HKAnchoredObjectQueryDescriptor(
            predicates: [.workout(datePredicate)],
            anchor: anchor,
            limit: limit
        )
        let result = try await descriptor.result(for: store)
        var events: [ExportEvent] = []
        events.reserveCapacity(result.addedSamples.count)
        for workout in result.addedSamples {
            let route = includeRoutes ? await routePoints(for: workout) : []
            events.append(.workout(Self.record(workout, route: route)))
        }
        return Batch(events: events, anchor: result.newAnchor, sampleCount: result.addedSamples.count)
    }

    /// The GPS track behind a workout. Apple writes these as loose GPX files
    /// next to the XML; a route that fails to load is not worth failing the
    /// export over, so it comes back empty.
    private func routePoints(for workout: HKWorkout) async -> [RoutePoint] {
        let predicate = HKQuery.predicateForObjects(from: workout)
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workoutRoute(predicate)],
            sortDescriptors: []
        )
        guard let routes = try? await descriptor.result(for: store), !routes.isEmpty else { return [] }
        var points: [RoutePoint] = []
        for route in routes {
            guard let locations = try? await collect(route) else { continue }
            points.append(contentsOf: locations.map {
                RoutePoint(
                    timestamp: $0.timestamp,
                    latitude: $0.coordinate.latitude,
                    longitude: $0.coordinate.longitude,
                    altitude: $0.altitude,
                    horizontalAccuracy: $0.horizontalAccuracy,
                    speed: $0.speed
                )
            })
        }
        return points
    }

    private func collect(_ route: HKWorkoutRoute) async throws -> [CLLocation] {
        var locations: [CLLocation] = []
        for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: store) {
            locations.append(location)
        }
        return locations
    }

    // MARK: - Activity summaries

    func activitySummaries(from startDate: Date?) async throws -> [ActivitySummaryRecord] {
        let calendar = Calendar.current
        let fields: Set<Calendar.Component> = [.year, .month, .day]
        var start = calendar.dateComponents(fields, from: startDate ?? Date.distantPast)
        if startDate == nil {
            // The rings did not exist before Watch OS 1; anything earlier is
            // guaranteed empty and only slows the query down.
            start = DateComponents(year: 2014, month: 1, day: 1)
        }
        start.calendar = calendar
        var end = calendar.dateComponents(fields, from: Date())
        end.calendar = calendar
        let predicate = HKQuery.predicate(forActivitySummariesBetweenStart: start, end: end)
        let summaries = try await HKActivitySummaryQueryDescriptor(predicate: predicate).result(for: store)
        return summaries.map(Self.record)
    }

    // MARK: - Electrocardiograms

    /// The ECG samples themselves, without their traces.
    ///
    /// A single trace is thirty seconds at 512 Hz. Reading them all before
    /// writing any would undo the point of the whole design, so the traces are
    /// fetched one at a time by `trace(for:)`.
    func electrocardiogramSamples(from startDate: Date?) async throws -> [HKElectrocardiogram] {
        let datePredicate = startDate.map {
            HKQuery.predicateForSamples(withStart: $0, end: nil, options: .strictStartDate)
        }
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.electrocardiogram(datePredicate)],
            sortDescriptors: [SortDescriptor(\.startDate)]
        )
        return try await descriptor.result(for: store)
    }

    func trace(for ecg: HKElectrocardiogram) async throws -> ElectrocardiogramRecord {
        var voltages: [(Double, Double)] = []
        voltages.reserveCapacity(ecg.numberOfVoltageMeasurements)
        let microvolts = HKUnit.voltUnit(with: .micro)
        for try await measurement in HKElectrocardiogramQueryDescriptor(ecg).results(for: store) {
            guard let quantity = measurement.quantity(for: .appleWatchSimilarToLeadI) else { continue }
            voltages.append((measurement.timeSinceSampleStart, quantity.doubleValue(for: microvolts)))
        }
        return Self.record(ecg, voltages: voltages)
    }

    // MARK: - Characteristics

    /// The "Me" card. Each getter throws when the user withheld that one field,
    /// which is a normal answer rather than a failure.
    func characteristics() -> [CharacteristicRecord] {
        var records: [CharacteristicRecord] = []
        if let components = try? store.dateOfBirthComponents(), let date = components.date {
            records.append(CharacteristicRecord(name: "DateOfBirth", value: ISO8601DateFormatter().string(from: date)))
        }
        if let sex = try? store.biologicalSex().biologicalSex,
           let label = HealthTypeCatalog.label(sex.rawValue, in: "HKBiologicalSex") {
            records.append(CharacteristicRecord(name: "BiologicalSex", value: label))
        }
        if let blood = try? store.bloodType().bloodType,
           let label = HealthTypeCatalog.label(blood.rawValue, in: "HKBloodType") {
            records.append(CharacteristicRecord(name: "BloodType", value: label))
        }
        if let skin = try? store.fitzpatrickSkinType().skinType,
           let label = HealthTypeCatalog.label(skin.rawValue, in: "HKFitzpatrickSkinType") {
            records.append(CharacteristicRecord(name: "FitzpatrickSkinType", value: label))
        }
        if let wheelchair = try? store.wheelchairUse().wheelchairUse,
           let label = HealthTypeCatalog.label(wheelchair.rawValue, in: "HKWheelchairUse") {
            records.append(CharacteristicRecord(name: "WheelchairUse", value: label))
        }
        if let mode = try? store.activityMoveMode().activityMoveMode,
           let label = HealthTypeCatalog.label(mode.rawValue, in: "HKActivityMoveMode") {
            records.append(CharacteristicRecord(name: "ActivityMoveMode", value: label))
        }
        return records
    }
}
