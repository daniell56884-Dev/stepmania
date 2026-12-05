import Foundation

/// Where the app gets its schedule from. Persisted in `UserDefaults`.
enum FeedSource: String, CaseIterable, Identifiable, Sendable {
    /// Generated in code, start times relative to now. No network, no cache.
    case mock
    /// `sample-schedule.json` bundled in the app, loaded through `ScheduleService`
    /// with a `file://` URL. Exercises the real decode and cache path offline.
    case bundledSample
    /// The user-configured HTTP(S) URL.
    case remote

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mock: "Built-in mock"
        case .bundledSample: "Bundled sample JSON"
        case .remote: "Remote URL"
        }
    }

    static var bundledSampleURL: URL? {
        Bundle.main.url(forResource: "sample-schedule", withExtension: "json")
    }
}
