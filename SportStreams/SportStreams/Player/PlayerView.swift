import AVKit
import SwiftUI

/// `AVPlayerViewController` wrapper: system transport controls, AirPlay,
/// Picture in Picture and Now Playing integration.
struct PlayerView: UIViewControllerRepresentable {
    let controller: PlayerController

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let viewController = AVPlayerViewController()
        viewController.allowsPictureInPicturePlayback = true
        viewController.canStartPictureInPictureAutomaticallyFromInline = true
        viewController.updatesNowPlayingInfoCenter = true
        viewController.delegate = context.coordinator
        viewController.player = controller.player
        controller.playerViewController = viewController
        return viewController
    }

    func updateUIViewController(_ viewController: AVPlayerViewController, context: Context) {
        context.coordinator.controller = controller
        if viewController.player !== controller.player, controller.playerViewController === viewController {
            viewController.player = controller.player
        }
    }

    static func dismantleUIViewController(_ viewController: AVPlayerViewController, coordinator: Coordinator) {
        if coordinator.controller.playerViewController === viewController {
            coordinator.controller.playerViewController = nil
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(controller: controller)
    }

    // AVKit's delegate protocol isn't main-actor annotated in the SDK, but AVKit
    // always calls it on the main thread; @preconcurrency checks that at run time.
    @MainActor
    final class Coordinator: NSObject, @preconcurrency AVPlayerViewControllerDelegate {
        var controller: PlayerController

        init(controller: PlayerController) {
            self.controller = controller
        }

        func playerViewControllerDidStartPictureInPicture(_ playerViewController: AVPlayerViewController) {
            controller.isPictureInPictureActive = true
        }

        func playerViewControllerDidStopPictureInPicture(_ playerViewController: AVPlayerViewController) {
            controller.isPictureInPictureActive = false
        }
    }
}
