import AVFoundation
import AVKit
import Observation
import SwiftUI

/// Owns the single `AVPlayer` used by the app, so playback (and background
/// audio / Picture in Picture) survives navigation.
@MainActor
@Observable
final class PlayerController {
    private(set) var player: AVPlayer?
    private(set) var currentStream: StreamSource?
    private(set) var currentEventID: MatchEvent.ID?
    var isPictureInPictureActive = false

    /// The on-screen controller, if any. Used to detach video while the app is
    /// in the background so audio keeps playing.
    @ObservationIgnored weak var playerViewController: AVPlayerViewController?
    @ObservationIgnored private var isVideoDetached = false

    /// Configures the shared audio session for background playback. Pairs with
    /// `UIBackgroundModes = [audio]` in Info.plist.
    static func configureAudioSession() {
        do {
            try AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, policy: .longFormVideo)
        } catch {
            print("Audio session configuration failed: \(error)")
        }
    }

    func play(_ stream: StreamSource, eventID: MatchEvent.ID) {
        if currentStream == stream, let player {
            player.play()
            return
        }

        var options: [String: Any] = [:]
        if let headers = stream.headers, !headers.isEmpty {
            // Widely used key for per-asset HTTP headers on HLS requests.
            options["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }
        let asset = AVURLAsset(url: stream.url, options: options)
        let item = AVPlayerItem(asset: asset)

        if let player {
            player.replaceCurrentItem(with: item)
        } else {
            player = AVPlayer(playerItem: item)
        }
        currentStream = stream
        currentEventID = eventID

        try? AVAudioSession.sharedInstance().setActive(true)
        player?.play()
    }

    func stop() {
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        currentStream = nil
        currentEventID = nil
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .background:
            // Video players pause when backgrounded; detaching the player from
            // its view keeps the audio going. PiP handles this itself.
            guard !isPictureInPictureActive, let playerViewController else { return }
            playerViewController.player = nil
            isVideoDetached = true
        case .active:
            guard isVideoDetached else { return }
            playerViewController?.player = player
            isVideoDetached = false
        default:
            break
        }
    }
}
