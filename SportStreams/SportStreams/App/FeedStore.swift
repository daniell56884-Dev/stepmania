import Foundation
import Observation

/// UI-facing state for the feed: where it comes from, what is loaded, how
/// fresh it is, and what is selected.
@MainActor
@Observable
final class FeedStore {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        /// Nothing to show: the load failed and there was no cached copy.
        case failed(ScheduleError)
    }

    /// Where the categories on screen came from.
    enum DataOrigin: Equatable {
        case mock
        case network
        case cache
    }

    private(set) var categories: [SportCategory] = []
    private(set) var phase: Phase = .idle
    private(set) var dataOrigin: DataOrigin?
    private(set) var lastUpdated: Date?
    /// Set when cached data is on screen because the network load failed.
    private(set) var staleReason: ScheduleError?

    var selectedCategoryID: SportCategory.ID?
    var selectedEventID: MatchEvent.ID?

    // MARK: Settings (persisted in UserDefaults)

    var source: FeedSource {
        didSet { defaults.set(source.rawValue, forKey: Keys.source) }
    }

    /// The feed URL used when `source == .remote`.
    var remoteURLString: String {
        didSet { defaults.set(remoteURLString, forKey: Keys.remoteURL) }
    }

    @ObservationIgnored private let service: ScheduleService
    @ObservationIgnored private let mockProvider: any FeedProvider
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var loadTask: Task<Void, Never>?

    private enum Keys {
        static let source = "feed.source"
        static let remoteURL = "feed.remoteURL"
    }

    init(
        service: ScheduleService = ScheduleService(),
        mockProvider: any FeedProvider = MockFeedProvider(),
        defaults: UserDefaults = .standard
    ) {
        self.service = service
        self.mockProvider = mockProvider
        self.defaults = defaults
        self.source = defaults.string(forKey: Keys.source).flatMap(FeedSource.init(rawValue:)) ?? .bundledSample
        self.remoteURLString = defaults.string(forKey: Keys.remoteURL) ?? ""
    }

    var selectedCategory: SportCategory? {
        categories.first { $0.id == selectedCategoryID }
    }

    var selectedEvent: MatchEvent? {
        guard let selectedEventID else { return nil }
        return categories.lazy.flatMap(\.events).first { $0.id == selectedEventID }
    }

    var isLoading: Bool { phase == .loading }

    /// The URL `ScheduleService` loads for the current source, or `nil` for the mock.
    var effectiveURLString: String? {
        switch source {
        case .mock: nil
        case .bundledSample: FeedSource.bundledSampleURL?.absoluteString ?? ""
        case .remote: remoteURLString
        }
    }

    // MARK: Loading

    /// Loads the feed. A newer call cancels an older one still in flight.
    ///
    /// The work runs in its own task, so a pull-to-refresh whose view is
    /// redrawn mid-refresh (which cancels the `.refreshable` task) doesn't
    /// abort the request.
    ///
    /// - Parameter forceReload: Bypass the HTTP cache (pull-to-refresh).
    func load(forceReload: Bool = false) async {
        loadTask?.cancel()
        let task = Task { await performLoad(forceReload: forceReload) }
        loadTask = task
        await task.value
    }

    /// Call after `source` or `remoteURLString` changes: drops data from the
    /// old source and loads the new one.
    func sourceDidChange() async {
        categories = []
        dataOrigin = nil
        lastUpdated = nil
        staleReason = nil
        selectedEventID = nil
        await load(forceReload: true)
    }

    func clearCache() async {
        await service.clearCache()
    }

    private func performLoad(forceReload: Bool) async {
        phase = .loading

        guard let urlString = effectiveURLString else {
            await loadMock()
            return
        }

        // Show the cached copy immediately at launch, then refresh it.
        if categories.isEmpty, let cached = await service.cachedSchedule(for: urlString) {
            guard !Task.isCancelled else { return }
            apply(cached.categories, origin: .cache, fetchedAt: cached.fetchedAt, staleReason: nil)
        }

        do {
            let snapshot = try await service.fetchSchedule(from: urlString, forceReload: forceReload)
            guard !Task.isCancelled else { return }
            let origin: DataOrigin = snapshot.origin == .network ? .network : .cache
            apply(snapshot.categories, origin: origin, fetchedAt: snapshot.fetchedAt, staleReason: snapshot.fallbackError)
            phase = .loaded
        } catch is CancellationError {
            // A newer load replaced this one; it owns `phase` now.
        } catch let error as ScheduleError {
            guard !Task.isCancelled else { return }
            categories = []
            dataOrigin = nil
            lastUpdated = nil
            staleReason = nil
            selectedEventID = nil
            phase = .failed(error)
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(.networkError(error.localizedDescription))
        }
    }

    private func loadMock() async {
        do {
            let categories = try await mockProvider.fetchCategories()
            guard !Task.isCancelled else { return }
            apply(categories, origin: .mock, fetchedAt: .now, staleReason: nil)
            phase = .loaded
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed(.decodingError(error.localizedDescription))
        }
    }

    private func apply(_ categories: [SportCategory], origin: DataOrigin, fetchedAt: Date, staleReason: ScheduleError?) {
        self.categories = categories
        dataOrigin = origin
        lastUpdated = fetchedAt
        self.staleReason = staleReason
        if selectedCategory == nil {
            selectedCategoryID = categories.first?.id
        }
        if selectedEventID != nil, selectedEvent == nil {
            selectedEventID = nil
        }
    }
}
