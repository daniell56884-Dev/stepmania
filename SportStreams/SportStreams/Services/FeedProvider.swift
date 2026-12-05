import Foundation

/// Source of sports categories, events and streams.
///
/// Implemented by `MockFeedProvider`. The remote feed goes through
/// `ScheduleService` instead, which also reports cache fallbacks and errors.
protocol FeedProvider: Sendable {
    func fetchCategories() async throws -> [SportCategory]
}

extension JSONDecoder {
    /// Decoder matching the feed's JSON conventions: ISO-8601 dates, with or
    /// without fractional seconds (`2026-12-05T18:00:00Z`, `…00.250Z`).
    static var feed: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = try? Date.ISO8601FormatStyle().parse(string) {
                return date
            }
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) {
                return date
            }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Expected an ISO-8601 date, got '\(string)'")
        }
        return decoder
    }
}

extension JSONEncoder {
    /// Encoder matching the feed's JSON conventions (ISO-8601 dates).
    static var feed: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
