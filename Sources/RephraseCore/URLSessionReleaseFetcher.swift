import Foundation

/// Fetches Anthropic's release files over HTTPS from `downloads.claude.ai` and nowhere else: a
/// redirect to another host or to plain HTTP is refused, and the redirect answer then fails like
/// any other answer but 200. Cancelling the calling task cancels the request.
public struct URLSessionReleaseFetcher: ReleaseFetching {
    private static let host = "downloads.claude.ai"

    /// Nothing cached: `latest` must be today's answer, and the download must not end up in a cache.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    public init() {}

    static func allowsRedirect(to url: URL) -> Bool {
        url.scheme?.lowercased() == "https" && url.host(percentEncoded: false)?.lowercased() == host
    }

    public func text(_ url: URL) async throws(InstallError) -> String {
        try Self.requireAllowed(url)
        let data: Data, response: URLResponse
        do {
            (data, response) = try await Self.session.data(for: URLRequest(url: url), delegate: RedirectGuard())
        } catch {
            throw Self.networkError(error)
        }
        try Self.requireOK(response)
        return String(decoding: data, as: UTF8.self)
    }

    public func download(_ url: URL, to destination: URL) async throws(InstallError) {
        try Self.requireAllowed(url)
        let temporary: URL, response: URLResponse
        do {
            (temporary, response) = try await Self.session.download(for: URLRequest(url: url), delegate: RedirectGuard())
        } catch {
            throw Self.networkError(error)
        }
        // Unlike the callback API, the async one leaves its temporary file to the caller.
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Self.requireOK(response)
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
        } catch {
            throw .network("couldn't save the download")
        }
    }

    private static func requireAllowed(_ url: URL) throws(InstallError) {
        guard allowsRedirect(to: url) else { throw .network("not Anthropic's download server") }
    }

    private static func requireOK(_ response: URLResponse) throws(InstallError) {
        guard let http = response as? HTTPURLResponse else { throw .network("unexpected answer") }
        guard http.statusCode == 200 else { throw .network("HTTP \(http.statusCode)") }
        // Every hop went through the redirect guard; this only makes sure of where it ended.
        guard let url = http.url, allowsRedirect(to: url) else { throw .network("not Anthropic's download server") }
    }

    private static func networkError(_ error: any Error) -> InstallError {
        guard let error = error as? URLError else { return .network("unexpected error") }
        return .network(shortDescription(of: error))
    }

    /// A few words for the menu line, in English like the rest of it (`localizedDescription` is
    /// a whole sentence in the system language).
    static func shortDescription(of error: URLError) -> String {
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: "offline"
        case .timedOut: "timed out"
        case .cannotFindHost, .dnsLookupFailed: "server not found"
        case .cannotConnectToHost: "server not reachable"
        case .networkConnectionLost: "connection lost"
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
             .clientCertificateRequired:
            "secure connection failed"
        case .cancelled: "cancelled"
        case .cannotCreateFile, .cannotOpenFile, .cannotWriteToFile, .cannotMoveFile, .cannotRemoveFile:
            "couldn't save the download"
        default: "error \(error.code.rawValue)"
        }
    }

    /// Lets a redirect through only to where a request could have gone in the first place.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            guard let url = request.url, URLSessionReleaseFetcher.allowsRedirect(to: url) else { return nil }
            return request
        }
    }
}
