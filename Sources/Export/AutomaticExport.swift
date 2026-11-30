import Foundation

/// Whether the app should export and send on its own, and how the last attempt
/// went.
///
/// Kept apart from the plan because it is not a decision about what to export;
/// it is a decision about whether anyone has to ask.
/// `UserDefaults` is thread safe and documented as such; the compiler has no
/// way to know, so the promise is made here.
struct AutomaticExport: @unchecked Sendable {
    struct Outcome: Codable, Sendable, Equatable {
        let ranAt: Date
        let records: Int
        let bytes: Int64
        /// Nil when it worked. Kept as text because that is all a person can
        /// act on, and the background run has nowhere to show anything else.
        let failure: String?
    }

    private let defaults: UserDefaults

    private enum Key {
        static let enabled = "automatic.enabled"
        static let outcome = "automatic.lastOutcome"
        static let keep = "automatic.keep"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isEnabled: Bool {
        get { defaults.bool(forKey: Key.enabled) }
        nonmutating set { defaults.set(newValue, forKey: Key.enabled) }
    }

    /// How many finished exports to leave on the phone. Zero means all of
    /// them, which is what it did before there was a choice.
    var keep: Int {
        get { defaults.integer(forKey: Key.keep) }
        nonmutating set { defaults.set(newValue, forKey: Key.keep) }
    }

    var lastOutcome: Outcome? {
        get {
            guard let data = defaults.data(forKey: Key.outcome) else { return nil }
            return try? JSONDecoder().decode(Outcome.self, from: data)
        }
        nonmutating set {
            defaults.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: Key.outcome)
        }
    }
}
