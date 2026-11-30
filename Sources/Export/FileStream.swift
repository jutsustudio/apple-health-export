import Foundation

/// An append-only text file with a buffer in front of it.
///
/// The whole point of the exporter is that nothing accumulates in memory, so
/// every writer holds one of these per output file and flushes on a byte
/// budget rather than at the end.
final class FileStream {
    let url: URL
    private let handle: FileHandle
    private var buffer = Data()
    private let flushThreshold: Int
    private(set) var bytesWritten: Int64 = 0

    init(url: URL, flushThreshold: Int = 512 * 1024) throws {
        self.url = url
        self.flushThreshold = flushThreshold
        let manager = FileManager.default
        try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        manager.createFile(atPath: url.path, contents: nil)
        handle = try FileHandle(forWritingTo: url)
        buffer.reserveCapacity(flushThreshold + 64 * 1024)
    }

    func write(_ string: String) {
        buffer.append(contentsOf: Array(string.utf8))
        if buffer.count >= flushThreshold {
            flush()
        }
    }

    func flush() {
        guard !buffer.isEmpty else { return }
        handle.write(buffer)
        bytesWritten += Int64(buffer.count)
        buffer.removeAll(keepingCapacity: true)
    }

    func close() {
        flush()
        try? handle.close()
    }
}
