import Foundation

/// Offline feed backed by well-known public HLS test streams, so the app has
/// something playable with no backend.
///
/// Start times are relative to "now" so there is always a mix of live and
/// upcoming events. The data is round-tripped through the feed's JSON
/// encoder/decoder so the `Codable` models are exercised on every load.
struct MockFeedProvider: FeedProvider {
    /// Simulated network latency.
    var latency: Duration = .milliseconds(400)

    func fetchCategories() async throws -> [SportCategory] {
        if latency > .zero {
            try await Task.sleep(for: latency)
        }
        let data = try JSONEncoder.feed.encode(Self.makeCategories(now: .now))
        return try JSONDecoder.feed.decode([SportCategory].self, from: data)
    }
}

// MARK: - Public test streams

extension MockFeedProvider {
    enum TestStream {
        /// Apple advanced example, fMP4 segments, multiple renditions.
        static let appleAdvancedFMP4 = url("https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")
        /// Apple advanced example, MPEG-TS segments.
        static let appleAdvancedTS = url("https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8")
        /// Apple basic 16:9 BipBop.
        static let appleBipBop16x9 = url("https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8")
        /// Apple basic 4:3 BipBop over plain HTTP (exercises the ATS exception).
        static let appleBipBop4x3HTTP = url("http://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_4x3/bipbop_4x3_variant.m3u8")
        /// Mux test stream: Big Buck Bunny.
        static let muxBigBuckBunny = url("https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")
        /// Unified Streaming demo: Tears of Steel.
        static let unifiedTearsOfSteel = url("https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8")
        /// Akamai 24/7 live test stream (a real sliding-window live playlist).
        static let akamaiLive = url("https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8")

        private static func url(_ string: StaticString) -> URL {
            guard let url = URL(string: "\(string)") else {
                preconditionFailure("Invalid test stream URL: \(string)")
            }
            return url
        }
    }
}

// MARK: - Fixture data

extension MockFeedProvider {
    static func makeCategories(now: Date) -> [SportCategory] {
        func minutes(_ value: Double) -> Date { now.addingTimeInterval(value * 60) }

        let exampleHeaders = [
            "User-Agent": "SportStreams/1.0 (iOS)",
            "Referer": "https://example.com/",
        ]

        return [
            SportCategory(
                id: "football",
                name: "Football",
                symbolName: "soccerball",
                events: [
                    MatchEvent(
                        id: "fb-1",
                        title: "Matchday 14",
                        homeTeam: "Riverside FC",
                        awayTeam: "Northgate United",
                        league: "Premier Test League",
                        startTime: minutes(-35),
                        isLive: true,
                        streams: [
                            StreamSource(id: "fb-1-main", label: "Main · Live", url: TestStream.akamaiLive),
                            StreamSource(id: "fb-1-alt", label: "Backup · fMP4", url: TestStream.appleAdvancedFMP4, headers: exampleHeaders),
                        ]
                    ),
                    MatchEvent(
                        id: "fb-2",
                        title: "Cup Quarter-final",
                        homeTeam: "Harbor City",
                        awayTeam: "Old Mill Athletic",
                        league: "National Test Cup",
                        startTime: minutes(90),
                        isLive: false,
                        streams: [
                            StreamSource(id: "fb-2-main", label: "Main · TS", url: TestStream.appleAdvancedTS),
                        ]
                    ),
                ]
            ),
            SportCategory(
                id: "basketball",
                name: "Basketball",
                symbolName: "basketball",
                events: [
                    MatchEvent(
                        id: "bb-1",
                        title: "Regular Season",
                        homeTeam: "Metro Comets",
                        awayTeam: "Lakeshore Waves",
                        league: "Test Basketball Association",
                        startTime: minutes(-12),
                        isLive: true,
                        streams: [
                            StreamSource(id: "bb-1-main", label: "Main · 16:9", url: TestStream.appleBipBop16x9),
                            StreamSource(id: "bb-1-http", label: "Local/HTTP · 4:3", url: TestStream.appleBipBop4x3HTTP),
                        ]
                    ),
                    MatchEvent(
                        id: "bb-2",
                        title: "Regular Season",
                        homeTeam: "Desert Hawks",
                        awayTeam: "Capital Kings",
                        league: "Test Basketball Association",
                        startTime: minutes(60 * 5),
                        isLive: false,
                        streams: [
                            StreamSource(id: "bb-2-main", label: "Main", url: TestStream.muxBigBuckBunny),
                        ]
                    ),
                ]
            ),
            SportCategory(
                id: "tennis",
                name: "Tennis",
                symbolName: "tennis.racket",
                events: [
                    MatchEvent(
                        id: "tn-1",
                        title: "Semi-final",
                        homeTeam: "A. Novak",
                        awayTeam: "R. Silva",
                        league: "Test Open",
                        startTime: minutes(-50),
                        isLive: true,
                        streams: [
                            StreamSource(id: "tn-1-main", label: "Centre Court", url: TestStream.unifiedTearsOfSteel),
                            StreamSource(id: "tn-1-alt", label: "Court Cam", url: TestStream.muxBigBuckBunny),
                        ]
                    ),
                ]
            ),
            SportCategory(
                id: "motorsport",
                name: "Motorsport",
                symbolName: "flag.checkered",
                events: [
                    MatchEvent(
                        id: "ms-1",
                        title: "Grand Prix · Qualifying",
                        homeTeam: "Grid",
                        awayTeam: "Clock",
                        league: "Test Racing Series",
                        startTime: minutes(60 * 26),
                        isLive: false,
                        streams: [
                            StreamSource(id: "ms-1-main", label: "World Feed", url: TestStream.appleAdvancedFMP4),
                            StreamSource(id: "ms-1-onboard", label: "Onboard", url: TestStream.unifiedTearsOfSteel, headers: exampleHeaders),
                        ]
                    ),
                ]
            ),
        ]
    }
}
