import Foundation

/// The exports already sitting on the phone.
///
/// A full run writes well over a gigabyte and nothing ever removed it, so a
/// few of them fill a device. They are plain folders in Documents, visible in
/// Files, and this is the same list the app shows — read from the disk each
/// time rather than remembered, because Files can delete them too.
struct ExportHistory: Sendable {
    /// Written by ExportEngine.directoryName.
    static let prefix = "HealthExport-"

    struct Entry: Identifiable, Sendable, Equatable {
        let url: URL
        let created: Date
        let bytes: Int64

        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    private let root: URL

    init(root: URL? = nil) {
        self.root = root ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Newest first, which is the order they are looked for in.
    func entries() -> [Entry] {
        let manager = FileManager.default
        let contents = (try? manager.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.creationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        return contents
            .filter { $0.lastPathComponent.hasPrefix(Self.prefix) }
            .compactMap { url in
                let values = try? url.resourceValues(forKeys: [.creationDateKey, .isDirectoryKey])
                guard values?.isDirectory == true else { return nil }
                return Entry(url: url,
                             created: values?.creationDate ?? .distantPast,
                             bytes: Self.size(of: url))
            }
            .sorted { $0.created > $1.created }
    }

    func total() -> Int64 {
        entries().reduce(0) { $0 + $1.bytes }
    }

    func remove(_ entry: Entry) throws {
        try FileManager.default.removeItem(at: entry.url)
    }

    /// Keeps the newest `count` and removes the rest. Called after a run, so
    /// a phone set to keep three never wakes up holding ten.
    @discardableResult
    func prune(keeping count: Int) -> Int {
        guard count > 0 else { return 0 }
        let doomed = entries().dropFirst(count)
        for entry in doomed {
            try? remove(entry)
        }
        return doomed.count
    }

    func removeAll() throws {
        for entry in entries() {
            try remove(entry)
        }
    }

    /// Walked rather than asked for: a directory's own size says nothing about
    /// what is inside it.
    private static func size(of directory: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard let walker = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: Array(keys)
        ) else { return 0 }

        var total: Int64 = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(forKeys: keys)
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total
    }
}
