import Foundation
import HealthKit

/// One sample, flattened to the shape every writer needs.
///
/// The fields mirror what Apple's own `export.xml` records, plus the source
/// bundle identifier, which the XML drops even though it is the only reliable
/// way to tell two apps with the same display name apart.
struct HealthRecord: Sendable {
    let type: String
    let uuid: UUID
    let startDate: Date
    let endDate: Date

    /// Present for quantity samples, in `unit`.
    let value: Double?
    let unit: String?

    /// Present for category samples. `valueLabel` resolves the raw integer
    /// through the value enum the SDK header names for this type.
    let categoryValue: Int?
    let valueLabel: String?

    let sourceName: String
    let sourceBundle: String
    let sourceVersion: String?
    let device: String?
    let metadata: [String: String]
}

/// A workout, with the per-activity statistics Apple attaches to it.
struct WorkoutRecord: Sendable {
    let uuid: UUID
    let activity: String
    let startDate: Date
    let endDate: Date
    let duration: TimeInterval
    let distanceKm: Double?
    let energyKcal: Double?
    let sourceName: String
    let sourceBundle: String
    let device: String?
    let metadata: [String: String]
    /// GPS track, when the workout has one and routes were requested.
    let route: [RoutePoint]
}

struct RoutePoint: Sendable {
    let timestamp: Date
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let horizontalAccuracy: Double
    let speed: Double
}

/// A day of the three Activity rings.
struct ActivitySummaryRecord: Sendable {
    let date: DateComponents
    let activeEnergy: Double
    let activeEnergyGoal: Double
    let exerciseMinutes: Double
    let exerciseGoal: Double
    let standHours: Double
    let standGoal: Double
    let moveMinutes: Double?
    let moveGoal: Double?
}

/// A single ECG, including the voltage trace. Apple exports these as loose
/// CSV files beside the XML; here they travel with everything else.
struct ElectrocardiogramRecord: Sendable {
    let uuid: UUID
    let startDate: Date
    let endDate: Date
    let classification: String
    let averageHeartRate: Double?
    let samplingFrequencyHz: Double?
    let sourceName: String
    let device: String?
    /// (offset in seconds, microvolts)
    let voltages: [(Double, Double)]
}

/// Samples HealthKit says belong together.
///
/// Blood pressure is the reason this exists: systolic and diastolic are two
/// ordinary quantity samples, and only the correlation records that one cuff
/// produced both. A meal is the same shape, with a dozen nutrients instead.
struct CorrelationRecord: Sendable {
    let uuid: UUID
    let type: String
    let startDate: Date
    let endDate: Date
    let sourceName: String
    let sourceBundle: String
    let device: String?
    let metadata: [String: String]
    let members: [HealthRecord]
}

/// Something that cannot change: date of birth, blood type, and friends.
struct CharacteristicRecord: Sendable {
    let name: String
    let value: String
}

/// Anything the reader produced, in the order it was read.
enum ExportEvent: Sendable {
    case record(HealthRecord)
    case correlation(CorrelationRecord)
    case workout(WorkoutRecord)
    case activitySummary(ActivitySummaryRecord)
    case electrocardiogram(ElectrocardiogramRecord)
    case characteristic(CharacteristicRecord)
}
