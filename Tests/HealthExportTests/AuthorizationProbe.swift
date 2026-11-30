import HealthKit
import Testing
@testable import HealthExport

/// The read set is validated before any prompt appears, and a type that may
/// not be asked about is reported by raising an Objective-C exception rather
/// than returning an error. There is nothing to catch: the process dies.
///
/// This is what killed the first build a tester ran:
///
///     Authorization to read the following types is disallowed:
///     HKCorrelationTypeIdentifierBloodPressure,
///     HKCorrelationTypeIdentifierFood
struct AuthorizationSetTests {
    @Test func theReadSetHasNoCorrelationTypes() {
        let offenders = HealthStoreReader.readTypes(for: .everything())
            .filter { $0 is HKCorrelationType }
            .map(\.identifier)
        #expect(offenders.isEmpty, "correlation types cannot be authorised: \(offenders)")
    }

    /// Blood pressure is still exportable: the correlation is read through the
    /// authorisation granted to the two quantity types inside it.
    @Test func theMembersOfACorrelationAreStillRequested() {
        let identifiers = Set(HealthStoreReader.readTypes(for: .everything()).map(\.identifier))
        #expect(identifiers.contains("HKQuantityTypeIdentifierBloodPressureSystolic"))
        #expect(identifiers.contains("HKQuantityTypeIdentifierBloodPressureDiastolic"))
        #expect(identifiers.contains("HKQuantityTypeIdentifierDietaryEnergyConsumed"))
    }

    @Test func everyRequestedTypeIsOneHealthKitAccepts() {
        // The classes HKHealthStore.requestAuthorization documents as valid to
        // read. Anything outside them is a crash waiting for a tester.
        for type in HealthStoreReader.readTypes(for: .everything()) {
            let allowed = type is HKSampleType
                || type is HKCharacteristicType
                || type is HKActivitySummaryType
            #expect(allowed, "\(type.identifier) is not a readable object type")
        }
    }
}
