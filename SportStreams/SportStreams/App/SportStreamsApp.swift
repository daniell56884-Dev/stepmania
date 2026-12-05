import SwiftUI

@main
struct SportStreamsApp: App {
    @State private var feed = FeedStore()
    @State private var playerController = PlayerController()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        PlayerController.configureAudioSession()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(feed)
                .environment(playerController)
        }
        .onChange(of: scenePhase) { _, newPhase in
            playerController.handleScenePhase(newPhase)
        }
    }
}
