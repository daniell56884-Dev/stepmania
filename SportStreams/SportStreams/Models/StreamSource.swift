import Foundation

/// A single playable stream for a match (e.g. a primary feed and a backup).
struct StreamSource: Identifiable, Codable, Hashable, Sendable {
    let id: String
    /// Human-readable label shown in the stream picker, e.g. "Main · 1080p".
    let label: String
    /// HLS playlist (`.m3u8`) or any other URL AVFoundation can open.
    let url: URL
    /// Optional HTTP headers sent with every playlist/segment request
    /// (e.g. `Referer`, `User-Agent`, an auth token).
    let headers: [String: String]?

    init(id: String, label: String, url: URL, headers: [String: String]? = nil) {
        self.id = id
        self.label = label
        self.url = url
        self.headers = headers
    }

    /// `true` when the stream is served over plain HTTP and therefore relies on
    /// the `NSAllowsArbitraryLoads` App Transport Security exception.
    var isInsecure: Bool { url.scheme?.lowercased() == "http" }
}
