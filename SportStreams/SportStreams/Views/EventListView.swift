import SwiftUI

struct EventListView: View {
    @Environment(FeedStore.self) private var feed
    let category: SportCategory
    @Binding var selection: MatchEvent.ID?

    var body: some View {
        List(selection: $selection) {
            if !category.liveEvents.isEmpty {
                Section("Live now") {
                    ForEach(category.liveEvents) { event in
                        NavigationLink(value: event.id) { EventRow(event: event) }
                    }
                }
            }
            if !category.upcomingEvents.isEmpty {
                Section("Upcoming") {
                    ForEach(category.upcomingEvents) { event in
                        NavigationLink(value: event.id) { EventRow(event: event) }
                    }
                }
            }
        }
        .navigationTitle(category.name)
        .refreshable { await feed.load(forceReload: true) }
        .overlay {
            if category.events.isEmpty {
                ContentUnavailableView("No matches", systemImage: category.symbolName)
            }
        }
    }
}

struct EventRow: View {
    let event: MatchEvent

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(event.league)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if event.isLive {
                    LiveBadge()
                } else {
                    Text(event.startTime, format: .dateTime.weekday(.abbreviated).hour().minute())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Text(event.matchup)
                .font(.headline)
            Text(event.title)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }
}

struct LiveBadge: View {
    var body: some View {
        Text("LIVE")
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(.red, in: .capsule)
            .foregroundStyle(.white)
    }
}
