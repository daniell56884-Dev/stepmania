# SportStreams (iOS)

SwiftUI iOS app separate from the StepMania sources. It builds and runs with no backend: the bundled `MockFeedProvider` serves public HLS test streams.

| Setting | Value |
|---|---|
| Xcode | 26 or later (project format 77, file-system-synchronized folders) |
| Swift | 6.0, strict concurrency `complete` |
| Deployment target | iOS 18.0 (iPhone and iPad) |
| Bundle ID | `com.example.SportStreams` (change it and pick a Team under Signing & Capabilities to run on a device) |

## Open and run

```sh
open SportStreams/SportStreams.xcodeproj
# or
xcodebuild -project SportStreams/SportStreams.xcodeproj -scheme SportStreams \
  -destination 'generic/platform=iOS Simulator' build
```

CI: `.github/workflows/sportstreams-ios.yml` builds the app, unsigned, for the iOS Simulator and for devices on a `macos-26` runner with the newest Xcode 26+ installed there. It runs whenever something in this folder changes, and you can also start it by hand from the Actions tab.

Files you add under `SportStreams/SportStreams/` join the target automatically. You don't need to edit the project file.

## Info.plist

`Config/Info.plist` is merged with the keys Xcode generates from the `INFOPLIST_KEY_*` build settings:

- `NSAppTransportSecurity` → `NSAllowsArbitraryLoads = YES`: allows plain-HTTP local or test streams. Narrow this to `NSExceptionDomains` before you submit to the App Store.
- `UIBackgroundModes = [audio]`: keeps playback going in the background. This works together with the `.playback` audio session set in `PlayerController.configureAudioSession()`. Video is detached from the player while the app is in the background unless Picture in Picture is active.

## Layout

```
SportStreams/
  App/        SportStreamsApp (entry point), FeedStore (@Observable feed + selection state)
  Models/     SportCategory, MatchEvent, StreamSource (Codable, Sendable value types)
  Services/   FeedProvider protocol, MockFeedProvider (public HLS test streams)
  Player/     PlayerController (@Observable, owns the AVPlayer), PlayerView (AVPlayerViewController)
  Views/      NavigationSplitView: sports → matches → match detail and stream picker
```

The models are immutable value types, so they decode cleanly and cross concurrency boundaries. The changing UI state lives in the `@Observable` `FeedStore` and `PlayerController` classes, which are `@MainActor`.

`StreamSource.headers` are attached to every playlist and segment request through the `AVURLAssetHTTPHeaderFieldsKey` asset option.

To use a real backend, write a type that conforms to `FeedProvider`, decode `[SportCategory]` with `JSONDecoder.feed` (ISO-8601 dates), and pass it to `FeedStore(provider:)` in `SportStreamsApp`.
