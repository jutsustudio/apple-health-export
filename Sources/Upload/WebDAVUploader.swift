import Foundation

struct UploadSettings: Sendable, Equatable {
    var endpoint: String
    var username: String
    var password: String

    var isUsable: Bool {
        !endpoint.isEmpty && URL(string: endpoint) != nil
    }

    private static let endpointKey = "upload.endpoint"
    private static let usernameKey = "upload.username"

    static func load() -> UploadSettings {
        UploadSettings(
            endpoint: UserDefaults.standard.string(forKey: endpointKey) ?? "",
            username: UserDefaults.standard.string(forKey: usernameKey) ?? "",
            password: Keychain.get("webdav") ?? ""
        )
    }

    func save() {
        UserDefaults.standard.set(endpoint, forKey: Self.endpointKey)
        UserDefaults.standard.set(username, forKey: Self.usernameKey)
        Keychain.set(password, for: "webdav")
    }
}

enum UploadError: LocalizedError {
    case badEndpoint
    case rejected(Int)

    var errorDescription: String? {
        switch self {
        case .badEndpoint: "That endpoint is not a URL."
        case .rejected(let code): "The server answered \(code)."
        }
    }
}

/// Reports how much of the body has gone out.
///
/// `URLSession.upload(for:fromFile:)` on its own returns when it is finished
/// and says nothing before that, which on a hundred megabytes is a spinner
/// that might as well be a freeze.
private final class ProgressReporter: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        guard totalBytesExpectedToSend > 0 else { return }
        onProgress(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}

/// A PUT to a WebDAV folder — which is what Nextcloud, and most of the rest of
/// a homelab, speaks. No SDK, no account, no third party in the middle.
struct WebDAVUploader: Sendable {
    let settings: UploadSettings

    /// Returns the name the file was stored under.
    func upload(_ file: URL, onProgress: (@Sendable (Double) -> Void)? = nil) async throws -> String {
        guard var base = URL(string: settings.endpoint) else { throw UploadError.badEndpoint }
        if base.path.hasSuffix("/") == false {
            base = base.appendingPathComponent("")
        }
        let target = base.appendingPathComponent(file.lastPathComponent)

        var request = URLRequest(url: target)
        request.httpMethod = "PUT"
        if !settings.username.isEmpty {
            let pair = "\(settings.username):\(settings.password)"
            let encoded = Data(pair.utf8).base64EncodedString()
            request.setValue("Basic \(encoded)", forHTTPHeaderField: "Authorization")
        }
        request.setValue("application/zip", forHTTPHeaderField: "Content-Type")

        let delegate = onProgress.map(ProgressReporter.init(onProgress:))
        let (_, response) = try await URLSession.shared.upload(
            for: request, fromFile: file, delegate: delegate
        )
        guard let http = response as? HTTPURLResponse else { throw UploadError.rejected(0) }
        guard (200..<300).contains(http.statusCode) else { throw UploadError.rejected(http.statusCode) }
        return file.lastPathComponent
    }
}
