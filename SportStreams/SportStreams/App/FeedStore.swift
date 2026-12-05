import Foundation
import Observation

/// UI-facing state for the feed: what is loaded and what is selected.
@MainActor
@Observable
final class FeedStore {
    enum Phase: Equatable {
        case idle
        case loading
        case loaded
        case failed(String)
    }

    private(set) var categories: [SportCategory] = []
    private(set) var phase: Phase = .idle
    var selectedCategoryID: SportCategory.ID?
    var selectedEventID: MatchEvent.ID?

    @ObservationIgnored private let provider: any FeedProvider

    init(provider: any FeedProvider = MockFeedProvider()) {
        self.provider = provider
    }

    var selectedCategory: SportCategory? {
        categories.first { $0.id == selectedCategoryID }
    }

    var selectedEvent: MatchEvent? {
        guard let selectedEventID else { return nil }
        return categories.lazy.flatMap(\.events).first { $0.id == selectedEventID }
    }

    func load() async {
        guard phase != .loading else { return }
        phase = .loading
        do {
            let categories = try await provider.fetchCategories()
            self.categories = categories
            if selectedCategoryID == nil || selectedCategory == nil {
                selectedCategoryID = categories.first?.id
            }
            phase = .loaded
        } catch is CancellationError {
            phase = categories.isEmpty ? .idle : .loaded
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }
}
