import Foundation

/// A sink for one output format.
///
/// Writers see the same stream of events in the same order and are expected to
/// keep nothing but their own running totals: a writer that buffers records is
/// the bug this whole app exists to avoid.
protocol ExportWriter: AnyObject {
    static var format: ExportFormat { get }
    init(directory: URL) throws
    func append(_ events: [ExportEvent]) throws
    func finish() throws
    /// Samples that a correlation will carry. A writer that nests its members
    /// uses this to avoid writing the same sample twice; the rest ignore it,
    /// because a UUID in one file and a grouping in another duplicates nothing.
    func exclude(_ uuids: Set<UUID>)
    var files: [URL] { get }
    var bytesWritten: Int64 { get }
}

extension ExportWriter {
    func exclude(_ uuids: Set<UUID>) {}
}

/// Minimal JSON emission.
///
/// `JSONEncoder` would mean a Codable conformance per record type and an
/// intermediate `Data` for every line; at a few million lines that is the
/// difference between an export you wait for and one you abandon.
enum JSONText {
    static func quoted(_ value: String) -> String {
        var out = "\""
        out.reserveCapacity(value.count + 2)
        for character in value.unicodeScalars {
            switch character {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if character.value < 0x20 {
                    out += String(format: "\\u%04x", character.value)
                } else {
                    out.unicodeScalars.append(character)
                }
            }
        }
        return out + "\""
    }

    static func object(_ pairs: [(String, String?)]) -> String {
        let body = pairs.compactMap { key, value in
            value.map { "\(quoted(key)):\($0)" }
        }
        return "{" + body.joined(separator: ",") + "}"
    }

    static func number(_ value: Double?) -> String? {
        guard let value, value.isFinite else { return nil }
        return String(value)
    }

    static func dictionary(_ values: [String: String]) -> String? {
        guard !values.isEmpty else { return nil }
        let body = values.sorted { $0.key < $1.key }
            .map { "\(quoted($0.key)):\(quoted($0.value))" }
        return "{" + body.joined(separator: ",") + "}"
    }
}
