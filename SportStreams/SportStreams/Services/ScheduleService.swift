import Foundation

/// The schedule that `ScheduleService` loaded, and where it came from.
struct ScheduleSnapshot: Sendable, Equatable {
    enum Origin: Sendable, Equatable {
        /// Fresh from the feed URL.
        case network
        /// The last good copy cached on disk.
        case cache
    }

    let categories: [SportCategory]
    let origin: Origin
    /// When this data was downloaded (for cached data, the original download time).
    let fetchedAt: Date
    /// Set when the network load failed and the cache was used instead.
    let fallbackError: ScheduleError?
}

/// Downloads the JSON schedule feed and keeps the last good copy on disk for
/// offline and fallback loading.
///
/// An actor, so the network, JSON decoding and file IO all stay off the main
/// thread. Errors thrown are `ScheduleError`, or `CancellationError` when the
/// calling task is cancelled.
actor ScheduleService {
    private let session: URLSession
    private let cacheFileURL: URL

    /// - Parameters:
    ///   - session: Inject a session with a custom `URLProtocol` for tests.
    ///   - cacheFileURL: Defaults to `Application Support/SportStreams/schedule-cache.json`.
    ///     Application Support rather than Caches, so the system doesn't purge
    ///     the offline copy under storage pressure.
    init(session: URLSession = .shared, cacheFileURL: URL? = nil) {
        self.session = session
        self.cacheFileURL = cacheFileURL ?? URL.applicationSupportDirectory
            .appending(path: "SportStreams", directoryHint: .isDirectory)
            .appending(path: "schedule-cache.json", directoryHint: .notDirectory)
    }

    // MARK: - Loading

    /// Fetches the feed at `urlString`. On success the result is written to the
    /// disk cache. If the request or decoding fails and a cached copy of the
    /// same URL exists, that copy is returned with `fallbackError` set;
    /// otherwise the error is thrown.
    ///
    /// - Parameter forceReload: Bypass the HTTP cache (pull-to-refresh).
    func fetchSchedule(from urlString: String, forceReload: Bool = false) async throws -> ScheduleSnapshot {
        let url = try Self.validatedURL(urlString)
        do {
            let feed = try await download(url, forceReload: forceReload)
            let fetchedAt = Date.now
            writeCache(CachedSchedule(sourceURL: url.absoluteString, fetchedAt: fetchedAt, feed: feed))
            return ScheduleSnapshot(categories: feed.categories, origin: .network, fetchedAt: fetchedAt, fallbackError: nil)
        } catch let error as ScheduleError {
            guard let cached = readCache(for: url) else { throw error }
            return ScheduleSnapshot(categories: cached.feed.categories, origin: .cache, fetchedAt: cached.fetchedAt, fallbackError: error)
        }
    }

    /// The cached copy of `urlString`'s feed, if one exists. Use it to show
    /// something immediately at launch, before the network answers.
    func cachedSchedule(for urlString: String) -> ScheduleSnapshot? {
        guard let url = try? Self.validatedURL(urlString), let cached = readCache(for: url) else { return nil }
        return ScheduleSnapshot(categories: cached.feed.categories, origin: .cache, fetchedAt: cached.fetchedAt, fallbackError: nil)
    }

    func clearCache() {
        try? FileManager.default.removeItem(at: cacheFileURL)
    }

    // MARK: - URL validation

    /// Accepts `https://`, `http://` (allowed by the app's ATS exception) and
    /// `file://` URLs; throws `.invalidURL` for anything else.
    static func validatedURL(_ string: String) throws(ScheduleError) -> URL {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw .invalidURL("No feed URL is set.")
        }
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased() else {
            throw .invalidURL("'\(trimmed)' is not a valid URL.")
        }
        switch scheme {
        case "http", "https":
            guard let host = url.host(), !host.isEmpty else {
                throw .invalidURL("'\(trimmed)' has no host.")
            }
        case "file":
            break
        default:
            throw .invalidURL("Unsupported scheme '\(scheme)'. Use http, https or file.")
        }
        return url
    }

    // MARK: - Network

    private func download(_ url: URL, forceReload: Bool) async throws -> ScheduleFeed {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.cachePolicy = forceReload ? .reloadIgnoringLocalCacheData : .useProtocolCachePolicy
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw ScheduleError(urlError: error)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ScheduleError.networkError(error.localizedDescription)
        }

        // file:// responses aren't HTTP; only check the status of HTTP ones.
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            let reason = HTTPURLResponse.localizedString(forStatusCode: http.statusCode)
            throw ScheduleError.networkError("Server returned HTTP \(http.statusCode) (\(reason)).")
        }
        try Task.checkCancellation()
        return try Self.decodeFeed(data)
    }

    /// Decodes a `ScheduleFeed` document, or a bare `[SportCategory]` array.
    static func decodeFeed(_ data: Data) throws(ScheduleError) -> ScheduleFeed {
        let decoder = JSONDecoder.feed
        do {
            return try decoder.decode(ScheduleFeed.self, from: data)
        } catch let feedError {
            // Accept a bare array too; if that also fails, report the
            // document-shaped error, which is the documented format.
            if let categories = try? decoder.decode([SportCategory].self, from: data) {
                return ScheduleFeed(categories: categories)
            }
            if let decodingError = feedError as? DecodingError {
                throw ScheduleError(decodingError: decodingError)
            }
            throw .decodingError(feedError.localizedDescription)
        }
    }

    // MARK: - Disk cache

    private struct CachedSchedule: Codable {
        let sourceURL: String
        let fetchedAt: Date
        let feed: ScheduleFeed
    }

    private func readCache(for url: URL) -> CachedSchedule? {
        guard let data = try? Data(contentsOf: cacheFileURL),
              let cached = try? JSONDecoder.feed.decode(CachedSchedule.self, from: data),
              cached.sourceURL == url.absoluteString
        else { return nil }
        return cached
    }

    private func writeCache(_ cached: CachedSchedule) {
        do {
            try FileManager.default.createDirectory(at: cacheFileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder.feed.encode(cached).write(to: cacheFileURL, options: [.atomic])
        } catch {
            // A failed cache write shouldn't fail the load.
            print("Schedule cache write failed: \(error)")
        }
    }
}
