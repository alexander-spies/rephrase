import Foundation

/// Fetches Anthropic's release files over HTTPS from `downloads.claude.ai` and nowhere else: a
/// redirect to another host or to plain HTTP is refused, and the redirect answer then fails the
/// request. Cancelling the calling task cancels the request.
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
            throw Self.installError(for: error)
        }
        if let failure = Self.installError(for: response) { throw failure }
        return String(decoding: data, as: UTF8.self)
    }

    public func download(_ url: URL, to destination: URL) async throws(InstallError) {
        try Self.requireAllowed(url)
        let temporary: URL, response: URLResponse
        do {
            (temporary, response) = try await Self.session.download(for: URLRequest(url: url), delegate: RedirectGuard())
        } catch {
            throw Self.installError(for: error)
        }
        // Unlike the callback API, the async one leaves its temporary file to the caller.
        defer { try? FileManager.default.removeItem(at: temporary) }
        if let failure = Self.installError(for: response) { throw failure }
        do {
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
        } catch {
            throw .couldNotSave
        }
    }

    private static func requireAllowed(_ url: URL) throws(InstallError) {
        guard allowsRedirect(to: url) else { throw .downloadFailed("not Anthropic's download server") }
    }

    /// Why an answer isn't the file, or nil when it is. The redirect guard refuses a redirect by
    /// handing back the redirect answer itself (URLSession follows every other one), so a 3xx
    /// means it led somewhere else.
    static func installError(for response: URLResponse) -> InstallError? {
        guard let http = response as? HTTPURLResponse else { return .downloadFailed("unexpected answer") }
        if (300..<400).contains(http.statusCode) { return .redirected }
        guard http.statusCode == 200 else { return .serverAnswered(statusCode: http.statusCode) }
        // Every hop went through the redirect guard; this only makes sure of where it ended.
        guard let url = http.url, allowsRedirect(to: url) else { return .redirected }
        return nil
    }

    /// Only errors about the connection read as "no connection", in a few words of English like
    /// the rest of the menu line (`localizedDescription` is a whole sentence in the system language).
    static func installError(for error: any Error) -> InstallError {
        guard let error = error as? URLError else { return .downloadFailed("unexpected error") }
        switch error.code {
        case .notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff: return .network("offline")
        case .timedOut: return .network("timed out")
        case .cannotFindHost, .dnsLookupFailed: return .network("server not found")
        case .cannotConnectToHost: return .network("server not reachable")
        case .networkConnectionLost: return .network("connection lost")
        case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .clientCertificateRejected,
             .clientCertificateRequired:
            return .network("secure connection failed")
        case .cannotCreateFile, .cannotOpenFile, .cannotWriteToFile, .cannotMoveFile, .cannotRemoveFile,
             .cannotCloseFile:
            return .couldNotSave
        case .cancelled: return .downloadFailed("cancelled")
        default: return .downloadFailed("error \(error.code.rawValue)")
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
