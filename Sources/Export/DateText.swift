import Foundation

/// Date formatting for the writers.
///
/// Held per writer rather than shared: `DateFormatter` is not thread safe, and
/// an export formats several million dates, so allocating one per call is not
/// an option either.
final class DateText {
    private let iso: DateFormatter
    private let apple: DateFormatter
    private let day: DateFormatter

    init(timeZone: TimeZone = .current) {
        iso = DateText.formatter("yyyy-MM-dd'T'HH:mm:ssZZZZZ", timeZone)
        // The shape Apple's own export.xml uses: local time, space separated,
        // offset without a colon.
        apple = DateText.formatter("yyyy-MM-dd HH:mm:ss Z", timeZone)
        day = DateText.formatter("yyyy-MM-dd", timeZone)
    }

    private static func formatter(_ format: String, _ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }

    func isoString(_ date: Date) -> String { iso.string(from: date) }
    func appleString(_ date: Date) -> String { apple.string(from: date) }
    /// Local calendar day, which is the key every daily table is grouped by.
    func dayString(_ date: Date) -> String { day.string(from: date) }
}
