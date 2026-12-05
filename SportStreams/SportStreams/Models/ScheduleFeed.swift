import Foundation

/// Top-level document of the remote schedule feed.
///
/// ```json
/// { "version": 1, "generatedAt": "2026-12-05T18:00:00Z", "categories": [ … ] }
/// ```
///
/// A bare `[SportCategory]` array is accepted too; see `ScheduleService`.
struct ScheduleFeed: Codable, Hashable, Sendable {
    var version: Int
    var generatedAt: Date?
    var categories: [SportCategory]

    init(version: Int = 1, generatedAt: Date? = nil, categories: [SportCategory]) {
        self.version = version
        self.generatedAt = generatedAt
        self.categories = categories
    }
}
