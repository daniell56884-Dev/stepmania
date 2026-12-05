import SwiftUI

struct CategorySidebar: View {
    @Environment(FeedStore.self) private var feed
    @Binding var selection: SportCategory.ID?
    @State private var isShowingSettings = false

    var body: some View {
        List(selection: $selection) {
            if feed.dataOrigin != nil {
                Section {
                    FeedStatusView()
                }
            }
            Section {
                ForEach(feed.categories) { category in
                    NavigationLink(value: category.id) {
                        CategoryRow(category: category)
                    }
                }
            }
        }
        .navigationTitle("Sports")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Feed Settings", systemImage: "gearshape") {
                    isShowingSettings = true
                }
            }
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
        }
        .overlay {
            if feed.categories.isEmpty {
                switch feed.phase {
                case .idle, .loading:
                    ProgressView("Loading schedule…")
                case .failed(let error):
                    ContentUnavailableView {
                        Label(error.title, systemImage: error.systemImage)
                    } description: {
                        Text(error.localizedDescription)
                    } actions: {
                        Button("Retry") { Task { await feed.load(forceReload: true) } }
                            .buttonStyle(.borderedProminent)
                        Button("Feed Settings") { isShowingSettings = true }
                    }
                case .loaded:
                    ContentUnavailableView("No sports in this feed", systemImage: "sportscourt")
                }
            }
        }
        .refreshable { await feed.load(forceReload: true) }
    }
}

private struct CategoryRow: View {
    let category: SportCategory

    var body: some View {
        Label {
            HStack {
                Text(category.name)
                Spacer()
                let live = category.liveEvents.count
                if live > 0 {
                    Text("\(live) live")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.red)
                }
            }
        } icon: {
            Image(systemName: category.symbolName)
        }
    }
}
