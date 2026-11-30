import Foundation

enum ArchiveError: LocalizedError {
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): "Could not zip the export: \(message)"
        }
    }
}

/// Zips an export folder.
///
/// `NSFileCoordinator` with `.forUploading` is the system's own zipper — the
/// one the share sheet uses — so there is no archive library to add.
enum Archive {
    static func zip(_ directory: URL) throws -> URL {
        var coordinatorError: NSError?
        var produced: URL?
        var moveError: Error?

        NSFileCoordinator().coordinate(readingItemAt: directory, options: [.forUploading], error: &coordinatorError) { temporary in
            let destination = FileManager.default.temporaryDirectory
                .appendingPathComponent(directory.lastPathComponent + ".zip")
            do {
                try? FileManager.default.removeItem(at: destination)
                // The coordinated copy disappears when this block returns.
                try FileManager.default.moveItem(at: temporary, to: destination)
                produced = destination
            } catch {
                moveError = error
            }
        }

        if let coordinatorError { throw coordinatorError }
        if let moveError { throw moveError }
        guard let produced else { throw ArchiveError.failed("no archive was produced") }
        return produced
    }
}
