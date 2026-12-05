# SportStreams (iOS)

SwiftUI iOS app separate from the StepMania sources. It builds and runs with no backend. By default it loads a bundled sample JSON feed, and you can switch it to a remote URL or a generated mock.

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

## Schedule feed

Tap the gear icon in the Sports list to pick a source. The choice is saved in `UserDefaults`.

| Source | Loaded by | Cached |
|---|---|---|
| Bundled sample JSON (default) | `ScheduleService`, from a `file://` URL to `Resources/sample-schedule.json` | yes |
| Remote URL | `ScheduleService`, using URLSession with async/await (`http`, `https` or `file`) | yes |
| Built-in mock | `MockFeedProvider`, with start times relative to now | no |

`ScheduleService` is an `actor`, so the download, the JSON decoding and the cache file IO all run off the main thread.

- **Errors:** `ScheduleError.invalidURL`, `.networkError` (connection problems, timeouts and any non-2xx HTTP status) and `.decodingError` (names the key path that failed). Each case has a title, a message and an SF Symbol for the UI.
- **Offline and fallback:** every successful load is saved to `Application Support/SportStreams/schedule-cache.json`, together with the URL it came from. If a later load fails, the saved copy of the same URL is shown with an orange "Showing saved schedule" banner that names the error. The error screen appears only when no saved copy exists. At launch the saved copy shows immediately while the network request runs.
- **Pull to refresh:** works on the Sports list and on each match list. It skips the HTTP cache, and a newer load cancels an older one.

### Feed format

[`SportStreams/Resources/sample-schedule.json`](SportStreams/Resources/sample-schedule.json) is a complete example:

```json
{
  "version": 1,
  "generatedAt": "2026-12-05T18:00:00Z",
  "categories": [
    {
      "id": "football", "name": "Football", "symbolName": "soccerball",
      "events": [
        {
          "id": "fb-101", "title": "Matchday 14",
          "homeTeam": "Riverside FC", "awayTeam": "Northgate United",
          "league": "Premier Test League",
          "startTime": "2026-12-05T17:30:00Z", "isLive": true,
          "streams": [
            { "id": "fb-101-main", "label": "Main · Live",
              "url": "https://cph-p2p-msl.akamaized.net/hls/live/2000341/test/master.m3u8" },
            { "id": "fb-101-backup", "label": "Backup · fMP4",
              "url": "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8",
              "headers": { "Referer": "https://example.com/" } }
          ]
        }
      ]
    }
  ]
}
```

- Dates are ISO-8601, with or without fractional seconds.
- `headers` is optional. Leave it out or set it to `null`.
- `symbolName` is an SF Symbol name.
- A bare top-level array of categories is also accepted.

To try the remote path, serve the sample file from your computer and point the app at it:

```sh
cd SportStreams/SportStreams/Resources && python3 -m http.server 8000
# in the app: Feed Settings → Remote URL → http://<your-mac-ip>:8000/sample-schedule.json
```

## Layout

```
SportStreams/
  App/        SportStreamsApp (entry point), FeedStore (@Observable: source setting, load state, selection)
  Models/     SportCategory, MatchEvent, StreamSource, ScheduleFeed (Codable, Sendable value types), FeedSource
  Services/   ScheduleService (actor: URLSession + disk cache), ScheduleError, FeedProvider, MockFeedProvider
  Resources/  sample-schedule.json
  Player/     PlayerController (@Observable, owns the AVPlayer), PlayerView (AVPlayerViewController)
  Views/      NavigationSplitView: sports → matches → match detail and stream picker; SettingsView, FeedStatusView
```

The models are immutable value types, so they decode cleanly and cross concurrency boundaries. The changing UI state lives in the `@Observable` `FeedStore` and `PlayerController` classes, which are `@MainActor`.

`StreamSource.headers` are attached to every playlist and segment request through the `AVURLAssetHTTPHeaderFieldsKey` asset option.
