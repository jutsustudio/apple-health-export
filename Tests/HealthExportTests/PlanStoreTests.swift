import Foundation
import Testing
@testable import HealthExport

struct PlanStoreTests {
    /// A suite of its own per test, so one never reads another's leftovers.
    private func emptyDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "PlanStoreTests-\(UUID().uuidString)"))
    }

    @Test func aFreshInstallSelectsEverything() throws {
        let plan = try PlanStore(defaults: emptyDefaults()).load()
        #expect(plan.types == ExportPlan.everything().types)
        #expect(plan.scope == .full)
    }

    @Test func choicesSurviveARestart() throws {
        let defaults = try emptyDefaults()
        var plan = ExportPlan.everything()
        plan.scope = .incremental
        plan.formats = [.csv]
        plan.types = ["HKQuantityTypeIdentifierStepCount"]
        PlanStore(defaults: defaults).save(plan)

        let restored = PlanStore(defaults: defaults).load()
        #expect(restored.scope == .incremental)
        #expect(restored.formats == [.csv])
        #expect(restored.types == ["HKQuantityTypeIdentifierStepCount"])
    }

    /// A plan saved by an older build can name a type this SDK no longer has.
    /// Carrying it forward would leave the selected count above the total for
    /// ever, and "select all" would never come out even.
    @Test func typesTheSdkNoLongerHasAreDropped() throws {
        let defaults = try emptyDefaults()
        var plan = ExportPlan.everything()
        plan.types = ["HKQuantityTypeIdentifierStepCount", "HKQuantityTypeIdentifierRetiredInIOS12"]
        PlanStore(defaults: defaults).save(plan)

        let restored = PlanStore(defaults: defaults).load()
        #expect(restored.types == ["HKQuantityTypeIdentifierStepCount"])
    }

    /// Writing nothing at all is never what was meant.
    @Test func aStoredListWithNoKnownFormatIsIgnored() throws {
        let defaults = try emptyDefaults()
        defaults.set(["punchcard"], forKey: "plan.formats")
        #expect(!PlanStore(defaults: defaults).load().formats.isEmpty)
    }
}

struct AutomaticExportTests {
    private func emptyDefaults() throws -> UserDefaults {
        try #require(UserDefaults(suiteName: "AutomaticExportTests-\(UUID().uuidString)"))
    }

    @Test func itIsOffUntilAskedFor() throws {
        #expect(AutomaticExport(defaults: try emptyDefaults()).isEnabled == false)
    }

    @Test func theSwitchAndTheLastAttemptSurviveARestart() throws {
        let defaults = try emptyDefaults()
        let store = AutomaticExport(defaults: defaults)
        store.isEnabled = true
        store.lastOutcome = .init(ranAt: Date(timeIntervalSince1970: 1_772_000_000),
                                  records: 4_211, bytes: 900_000, failure: nil)

        let reopened = AutomaticExport(defaults: defaults)
        #expect(reopened.isEnabled)
        #expect(reopened.lastOutcome?.records == 4_211)
        #expect(reopened.lastOutcome?.failure == nil)
    }

    /// A failed attempt has to be legible afterwards: the background run has
    /// nowhere to report to while it is happening.
    @Test func aFailureIsKeptAsSomethingReadable() throws {
        let defaults = try emptyDefaults()
        let store = AutomaticExport(defaults: defaults)
        store.lastOutcome = .init(ranAt: Date(), records: 0, bytes: 0, failure: "The server answered 507.")
        #expect(AutomaticExport(defaults: defaults).lastOutcome?.failure == "The server answered 507.")
    }
}
