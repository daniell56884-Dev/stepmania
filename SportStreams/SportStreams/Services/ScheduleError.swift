import Foundation

/// The failures `ScheduleService` reports. Payloads are human-readable details
/// so the type stays `Equatable` and `Sendable`.
enum ScheduleError: Error, Equatable, Sendable {
    /// The configured feed URL is empty, malformed, or uses an unsupported scheme.
    case invalidURL(String)
    /// The request failed: no connection, timeout, TLS, or a non-2xx HTTP status.
    case networkError(String)
    /// The response arrived but doesn't match the feed's JSON schema.
    case decodingError(String)
}

extension ScheduleError: LocalizedError {
    var title: String {
        switch self {
        case .invalidURL: "Invalid feed URL"
        case .networkError: "Network error"
        case .decodingError: "Unreadable feed"
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidURL(let detail), .networkError(let detail), .decodingError(let detail):
            "\(title): \(detail)"
        }
    }

    var systemImage: String {
        switch self {
        case .invalidURL: "link.badge.plus"
        case .networkError: "wifi.exclamationmark"
        case .decodingError: "doc.badge.ellipsis"
        }
    }
}

extension ScheduleError {
    /// Maps a URLSession error to `.networkError`.
    init(urlError error: URLError) {
        self = .networkError("\(error.localizedDescription) (URLError \(error.code.rawValue))")
    }

    /// Maps a `DecodingError` to `.decodingError`, naming the offending key path.
    init(decodingError error: DecodingError) {
        func path(_ context: DecodingError.Context) -> String {
            let path = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? ".\($0.stringValue)" }.joined()
            return path.isEmpty ? "root" : String(path.drop { $0 == "." })
        }
        switch error {
        case .keyNotFound(let key, let context):
            self = .decodingError("missing key '\(key.stringValue)' at \(path(context))")
        case .typeMismatch(let type, let context):
            self = .decodingError("expected \(type) at \(path(context))")
        case .valueNotFound(let type, let context):
            self = .decodingError("null \(type) at \(path(context))")
        case .dataCorrupted(let context):
            self = .decodingError("\(context.debugDescription) at \(path(context))")
        @unknown default:
            self = .decodingError(error.localizedDescription)
        }
    }
}
