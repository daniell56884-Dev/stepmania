import Foundation

/// A sport (Football, Basketball, …) and the events that belong to it.
struct SportCategory: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let name: String
    /// SF Symbol shown next to the category name.
    let symbolName: String
    var events: [MatchEvent]

    var liveEvents: [MatchEvent] {
        events.filter(\.isLive).sorted { $0.startTime < $1.startTime }
    }

    var upcomingEvents: [MatchEvent] {
        events.filter { !$0.isLive }.sorted { $0.startTime < $1.startTime }
    }
}
