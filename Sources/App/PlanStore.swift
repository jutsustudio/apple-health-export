import Foundation

/// Remembers the last plan between launches.
///
/// Separate from the view model because it is the one piece of it worth
/// testing on its own, and because restoring is not simply reading back what
/// was written: a plan saved by an older build can name types the SDK this
/// build was compiled against no longer has.
struct PlanStore {
    private let defaults: UserDefaults

    private enum Key {
        static let formats = "plan.formats"
        static let scope = "plan.scope"
        static let types = "plan.types"
        static let start = "plan.startDate"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func load() -> ExportPlan {
        var plan = ExportPlan.everything()

        if let stored = defaults.array(forKey: Key.formats) as? [String] {
            let formats = Set(stored.compactMap(ExportFormat.init(rawValue:)))
            // An empty set would make the run write nothing at all, so a
            // stored list that no longer names any known format is ignored.
            if !formats.isEmpty { plan.formats = formats }
        }

        if let scope = defaults.string(forKey: Key.scope).flatMap(ExportScope.init(rawValue:)) {
            plan.scope = scope
        }

        if let stored = defaults.array(forKey: Key.types) as? [String] {
            // Kept only where the catalog still agrees: a type that has left
            // the SDK would otherwise sit in the count for ever, and the
            // "select all" check would never come out even.
            let known = plan.types.intersection(stored)
            if !known.isEmpty { plan.types = known }
        }

        if let start = defaults.object(forKey: Key.start) as? Date {
            plan.startDate = start
        }

        return plan
    }

    func save(_ plan: ExportPlan) {
        defaults.set(plan.formats.map(\.rawValue), forKey: Key.formats)
        defaults.set(plan.scope.rawValue, forKey: Key.scope)
        defaults.set(Array(plan.types), forKey: Key.types)
        defaults.set(plan.startDate, forKey: Key.start)
    }
}
