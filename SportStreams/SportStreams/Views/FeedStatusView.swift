import SwiftUI

/// Banner shown above the sports list: offline fallback warning, or where the
/// data came from and how old it is.
struct FeedStatusView: View {
    @Environment(FeedStore.self) private var feed

    var body: some View {
        if let staleReason = feed.staleReason {
            VStack(alignment: .leading, spacing: 4) {
                Label("Showing saved schedule", systemImage: staleReason.systemImage)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.orange)
                Text(staleReason.localizedDescription)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let lastUpdated = feed.lastUpdated {
                    Text("Saved \(lastUpdated, format: .relative(presentation: .named)). Pull to retry.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        } else if let origin = feed.dataOrigin {
            HStack(spacing: 6) {
                Image(systemName: symbol(for: origin))
                if let lastUpdated = feed.lastUpdated {
                    Text("\(label(for: origin)) · updated \(lastUpdated, format: .relative(presentation: .named))")
                } else {
                    Text(label(for: origin))
                }
                if feed.isLoading {
                    Spacer()
                    ProgressView().controlSize(.mini)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private func label(for origin: FeedStore.DataOrigin) -> String {
        switch origin {
        case .mock: "Mock data"
        case .network: "Live feed"
        case .cache: "Saved copy"
        }
    }

    private func symbol(for origin: FeedStore.DataOrigin) -> String {
        switch origin {
        case .mock: "hammer"
        case .network: "antenna.radiowaves.left.and.right"
        case .cache: "internaldrive"
        }
    }
}
