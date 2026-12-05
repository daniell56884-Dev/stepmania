import SwiftUI

struct CategorySidebar: View {
    @Environment(FeedStore.self) private var feed
    @Binding var selection: SportCategory.ID?

    var body: some View {
        List(feed.categories, selection: $selection) { category in
            NavigationLink(value: category.id) {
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
        .navigationTitle("Sports")
        .overlay {
            switch feed.phase {
            case .loading where feed.categories.isEmpty:
                ProgressView()
            case .failed(let message):
                ContentUnavailableView {
                    Label("Couldn't load feed", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Retry") { Task { await feed.load() } }
                }
            default:
                EmptyView()
            }
        }
        .refreshable { await feed.load() }
    }
}
