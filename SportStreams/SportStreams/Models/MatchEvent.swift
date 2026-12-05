import Foundation

/// A fixture with one or more stream sources.
struct MatchEvent: Identifiable, Codable, Hashable, Sendable {
    let id: String
    let title: String
    let homeTeam: String
    let awayTeam: String
    let league: String
    let startTime: Date
    var isLive: Bool
    var streams: [StreamSource]

    var matchup: String { "\(homeTeam) vs \(awayTeam)" }
}
