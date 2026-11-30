import HealthKit
import Testing
@testable import HealthExport

/// Guards the generated catalog against the SDK it was generated from.
///
/// The generator reads comments out of a C header; these tests are what turn
/// that from a clever trick into something safe to ship. A wrong unit here
/// would not throw at runtime, it would trap.
struct CatalogTests {
    @Test func everyQuantityIdentifierResolves() {
        for quantity in HealthTypeCatalog.quantities {
            #expect(quantity.type != nil, "\(quantity.rawIdentifier) is not a type in this SDK")
        }
    }

    @Test func everyQuantityUnitFitsItsType() {
        for quantity in HealthTypeCatalog.quantities {
            guard let type = quantity.type else { continue }
            let unit = HKUnit(from: quantity.unit)
            #expect(type.is(compatibleWith: unit), "\(quantity.name) cannot be read in \(quantity.unit)")
        }
    }

    /// The header over-promises: some identifiers it marks as available on
    /// iOS have no type behind them. Nothing may reach a query unless the
    /// store agrees it exists.
    @Test func everyPlannedTypeResolves() {
        let unresolved = ExportPlan.everything().types.filter { HealthStoreReader.objectType(forRaw: $0) == nil }
        #expect(unresolved.isEmpty)
    }

    @Test func availableIsNeverLargerThanTheHeader() {
        #expect(HealthTypeCatalog.availableCategories.count <= HealthTypeCatalog.categories.count)
        #expect(HealthTypeCatalog.availableQuantities.count <= HealthTypeCatalog.quantities.count)
    }

    @Test func identifiersAreUnique() {
        let raw = HealthTypeCatalog.quantities.map(\.rawIdentifier) + HealthTypeCatalog.categories.map(\.rawIdentifier)
        #expect(Set(raw).count == raw.count)
    }

    @Test func catalogCoversTheStore() {
        // The SDK this was written against carries 120 quantity and 69
        // category types. A large drop means the generator stopped matching
        // the header rather than that Apple removed anything.
        #expect(HealthTypeCatalog.quantities.count >= 100)
        #expect(HealthTypeCatalog.categories.count >= 60)
    }

    @Test func sleepValuesReadAsNames() {
        #expect(HealthTypeCatalog.label(HKCategoryValueSleepAnalysis.asleepDeep.rawValue, in: "HKCategoryValueSleepAnalysis") == "AsleepDeep")
        #expect(HealthTypeCatalog.label(HKCategoryValueSleepAnalysis.inBed.rawValue, in: "HKCategoryValueSleepAnalysis") == "InBed")
    }

    @Test func workoutTypesReadAsNames() {
        #expect(HealthTypeCatalog.label(Int(HKWorkoutActivityType.running.rawValue), in: "HKWorkoutActivityType") == "Running")
        #expect(HealthTypeCatalog.label(Int(HKWorkoutActivityType.traditionalStrengthTraining.rawValue), in: "HKWorkoutActivityType") == "TraditionalStrengthTraining")
    }

    @Test func unknownEnumsGiveNothingRatherThanGuessing() {
        #expect(HealthTypeCatalog.label(9_999, in: "HKCategoryValueSleepAnalysis") == nil)
        #expect(HealthTypeCatalog.label(0, in: nil) == nil)
    }

    /// Apple documents heart rate as count/s, which is right and useless: a
    /// pulse of 74 comes out as 1.2333. The catalog overrides it, and the
    /// override is only safe because the type accepts the unit — which
    /// everyQuantityUnitFitsItsType checks for every entry.
    @Test func ratesAreReadPerMinuteNotPerSecond() {
        let rates = ["HeartRate", "RespiratoryRate"]
        for name in rates {
            let entry = HealthTypeCatalog.quantities.first { $0.name == name }
            #expect(entry?.unit == "count/min", "\(name) would export in \(entry?.unit ?? "nothing")")
        }
    }

    @Test func friendlyNamesLoseThePrefix() {
        #expect(ExportEngine.friendlyName("HKQuantityTypeIdentifierStepCount") == "Step Count")
        #expect(ExportEngine.friendlyName("HKCategoryTypeIdentifierSleepAnalysis") == "Sleep Analysis")
    }
}
