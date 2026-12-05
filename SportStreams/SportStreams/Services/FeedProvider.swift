import Foundation

/// Source of sports categories, events and streams.
///
/// Swap `MockFeedProvider` for a network-backed implementation that decodes
/// `[SportCategory]` with `JSONDecoder.feed` once a real backend exists.
protocol FeedProvider: Sendable {
    func fetchCategories() async throws -> [SportCategory]
}

extension JSONDecoder {
    /// Decoder matching the feed's JSON conventions (ISO-8601 dates).
    static var feed: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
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
