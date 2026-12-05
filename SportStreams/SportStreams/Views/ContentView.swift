import SwiftUI

struct ContentView: View {
    @Environment(FeedStore.self) private var feed

    var body: some View {
        @Bindable var feed = feed

        NavigationSplitView {
            CategorySidebar(selection: $feed.selectedCategoryID)
        } content: {
            if let category = feed.selectedCategory {
                EventListView(category: category, selection: $feed.selectedEventID)
            } else {
                ContentUnavailableView("Pick a sport", systemImage: "sportscourt")
            }
        } detail: {
            if let event = feed.selectedEvent {
                MatchDetailView(event: event)
                    .id(event.id)
            } else {
                ContentUnavailableView("No match selected", systemImage: "play.tv", description: Text("Choose a match to start watching."))
            }
        }
        .task {
            if feed.phase == .idle {
                await feed.load()
            }
        }
    }
}

#Preview {
    ContentView()
        .environment(FeedStore(mockProvider: MockFeedProvider(latency: .zero)))
        .environment(PlayerController())
}
