import SwiftUI

struct MatchDetailView: View {
    let event: MatchEvent
    @Environment(PlayerController.self) private var playerController

    private var isPlayingThisEvent: Bool {
        playerController.currentEventID == event.id && playerController.player != nil
    }

    var body: some View {
        List {
            Section {
                Group {
                    if isPlayingThisEvent {
                        PlayerView(controller: playerController)
                    } else {
                        posterPlaceholder
                    }
                }
                .aspectRatio(16 / 9, contentMode: .fit)
                .listRowInsets(EdgeInsets())
            }

            Section {
                LabeledContent("League", value: event.league)
                LabeledContent("Kick-off") {
                    Text(event.startTime, format: .dateTime.weekday().day().month().hour().minute())
                }
                if !event.isLive {
                    LabeledContent("Starts") {
                        Text(event.startTime, style: .relative)
                    }
                }
            } header: {
                HStack {
                    Text(event.title)
                    if event.isLive { LiveBadge() }
                }
            }

            Section("Streams") {
                ForEach(event.streams) { stream in
                    Button {
                        playerController.play(stream, eventID: event.id)
                    } label: {
                        StreamRow(stream: stream, isCurrent: isPlayingThisEvent && playerController.currentStream == stream)
                    }
                    .foregroundStyle(.primary)
                }
            }
        }
        .navigationTitle(event.matchup)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // Auto-start live events; upcoming ones wait for the user.
            if event.isLive, playerController.currentEventID != event.id, let first = event.streams.first {
                playerController.play(first, eventID: event.id)
            }
        }
    }

    private var posterPlaceholder: some View {
        ZStack {
            Rectangle().fill(.black.gradient)
            VStack(spacing: 8) {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 48))
                Text(event.isLive ? "Choose a stream" : "Preview a stream")
                    .font(.callout)
            }
            .foregroundStyle(.white.opacity(0.85))
        }
    }
}

private struct StreamRow: View {
    let stream: StreamSource
    let isCurrent: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(stream.label)
                Text(stream.url.host() ?? stream.url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if stream.isInsecure {
                Image(systemName: "lock.open")
                    .foregroundStyle(.orange)
                    .accessibilityLabel("Plain HTTP")
            }
            if stream.headers?.isEmpty == false {
                Image(systemName: "list.bullet.rectangle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Custom headers")
            }
            if isCurrent {
                Image(systemName: "speaker.wave.2.fill")
                    .foregroundStyle(.tint)
                    .accessibilityLabel("Now playing")
            }
        }
        .contentShape(.rect)
    }
}

#Preview {
    NavigationStack {
        MatchDetailView(event: MockFeedProvider.makeCategories(now: .now)[0].events[0])
    }
    .environment(PlayerController())
}
