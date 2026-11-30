import Foundation
import HealthKit

/// Remembers where each type was left off.
///
/// An `HKQueryAnchor` is what makes a second export cheap: HealthKit replays
/// only what was added or deleted since the anchor was issued. Losing the file
/// costs a full re-read, never wrong data, so it lives in Application Support
/// with no migration story.
final class AnchorStore {
    private let url: URL
    private var anchors: [String: Data]

    init(directory: URL? = nil) {
        let base = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        url = base.appendingPathComponent("anchors.plist")
        let stored = try? Data(contentsOf: url)
        let decoded = stored.flatMap {
            try? PropertyListDecoder().decode([String: Data].self, from: $0)
        }
        anchors = decoded ?? [:]
    }

    func anchor(for type: String) -> HKQueryAnchor? {
        guard let data = anchors[type] else { return nil }
        return try? NSKeyedUnarchiver.unarchivedObject(ofClass: HKQueryAnchor.self, from: data)
    }

    func set(_ anchor: HKQueryAnchor, for type: String) {
        guard let data = try? NSKeyedArchiver.archivedData(withRootObject: anchor, requiringSecureCoding: true) else {
            return
        }
        anchors[type] = data
    }

    func reset() {
        anchors.removeAll()
        try? FileManager.default.removeItem(at: url)
    }

    /// Written once at the end of a run: a crash mid-export should repeat the
    /// run, not skip the part that never reached a file.
    func save() {
        guard let data = try? PropertyListEncoder().encode(anchors) else { return }
        try? data.write(to: url, options: .atomic)
    }
}
