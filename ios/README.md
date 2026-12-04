# StepMania for iPhone / iPad (incl. iPhone Duo)

This is a port of the full StepMania 5 engine (themes, Lua, noteskins and
.sm/.ssc/.dwi song packs) to iOS, built for the foldable iPhone Duo but
working on any recent iPhone or iPad.

## What's different on iOS

* **Touch controls at the bottom of the screen.** The game runs in the
  top part of the screen, and native controls fill the bottom part:
  * **During a song:** one big pad per column, each with an arrow
    indicator that lights up while you hold it. You can hold several pads
    at once for jumps, and slide your finger from pad to pad. A small "Hold
    to exit" button sits above the pads, so holding it works like holding
    Back on a cabinet.
  * **In menus:** ◀ ▲ ▼ ▶, Folders, Select, Back, Keyboard and Start.
  The pads press whatever keys are bound in *Options → Config Key/Joy
  Mappings*, so remapping still works.
* **The iPhone keyboard** pops up on its own on any text-entry screen, such
  as profile names or edit-mode text. In other menus, the Keyboard key on the
  menu deck opens it. Accented and non-Latin characters work.
* **Gestures in menus:** swipe on the game area to move ◀ ▲ ▼ ▶, and
  tap with two fingers to go back.
* **Uses the whole screen without cutting anything off.** StepMania themes
  are laid out for shapes between 4:3 and 16:9. The game is drawn across the
  full width at the largest shape that fits, and the controls fill the rest:
  * **Portrait:** a 4:3 picture (like an arcade screen) with large pads below.
  * **Landscape:** a 16:9 picture over a slimmer row of pads.
* **Folding and unfolding (iPhone Duo).** The layout is recomputed when you
  switch between the 5.4" outer screen (1398×2034) and the 7.6" inner screen
  (1878×2670), or rotate the phone. The theme re-lays itself out at the next
  safe moment: on the title/attract screens, or whenever nobody has joined. It
  never happens in the middle of a song or while you're picking one. Until
  then the picture is scaled to fit.
* **Low-latency audio** through RemoteIO, with a 5 ms buffer.
* **Songs from iCloud Drive.** Tap **Folders** on the menu controls, then
  **Link a folder…**, and pick any folder in iCloud Drive (or anywhere in
  Files). The app remembers it and loads it on every launch, with no copying.
  It works out what you picked:
  * a whole StepMania folder (containing `Songs/`, `Themes/`, `NoteSkins/`…),
  * a folder full of song packs,
  * a single pack,
  * or a single song.
  Files that are only stored in iCloud are downloaded in the background.
  Linked folders are read-only, so the game never changes anything in your
  iCloud. Restart after linking (or use *Options → Reload Songs*). Open the
  same menu to unlink a folder or to download everything now.
* **Your files** live in the Files app under *On My iPhone → StepMania*.
  Copy song packs into `StepMania/Songs/<Pack Name>/<Song>/`. Themes,
  NoteSkins, Courses and your profile (`Save/`) live there too.
* Turn the on-screen controls off (for a controller, keyboard or USB dance
  pad) by setting `TouchControls=0` in `Save/Preferences.ini`.

Not included yet: movie backgrounds (FFmpeg is off on iOS, so songs show
their static background instead).

## Building the .ipa (no Mac needed)

The build runs on GitHub's free macOS machines:

1. Fork https://github.com/stepmania/stepmania on GitHub.
2. Put this port's files into your fork. The easiest way from Windows is the
   web page: unzip the port, open your fork on GitHub, then choose **Add file →
   Upload files**. Drag *the contents* of the unzipped folder (`src`,
   `extern`, `Build`, `.github`, `CMake`, `StepmaniaCore.cmake`) into the
   page and commit.
   With git instead: `git apply stepmania-ios.patch`, then commit and push.
3. Open the **Actions** tab of your fork and click the button to enable
   workflows. Forks have them turned off at first.
4. Choose **iOS IPA → Run workflow**. A pushed commit also starts it. The
   build takes about 20–30 minutes.
5. When it's green, open the run and download **StepMania-iOS** under
   *Artifacts*. Unzip it to get `StepMania.ipa`.

If the build fails, open the failed step, copy the last ~100 lines of its
log, and send them back for a fix.

## Installing on the phone (from Windows)

The .ipa is unsigned. A sideloading tool signs it with your Apple ID:

1. Install **Sideloadly** (sideloadly.io). Also install **iTunes** and
   **iCloud** from Apple's website (the Microsoft Store versions don't work
   with Sideloadly).
2. Connect the iPhone by USB and trust the computer.
3. Drag `StepMania.ipa` into Sideloadly, enter your Apple ID and press
   Start.
4. On the iPhone, open **Settings → Privacy & Security → Developer Mode** and
   turn it on (the phone restarts). Then go to **Settings → General → VPN &
   Device Management** and trust your Apple ID.

With a free Apple ID the app has to be re-signed every 7 days; Sideloadly
can do that over Wi-Fi. A paid developer account makes that a year. AltStore
works the same way.

## How it works (for developers)

| Piece | File(s) |
|---|---|
| SDL3 window, event loop, fold-aware layout | `src/archutils/SDL/SDLPlatform.*` |
| OpenGL window driver (gl4es on iOS) | `src/arch/LowLevelWindow/LowLevelWindow_SDL.*` |
| Keyboard, text input, gestures, deck logic | `src/arch/InputHandler/InputHandler_SDL.*` |
| UIKit control deck + loading text | `src/archutils/iOS/TouchDeck_iOS.mm` |
| Loading window that keeps iOS happy | `src/arch/LoadingWindow/LoadingWindow_SDL.*` |
| RemoteIO audio | `src/arch/Sound/RageSoundDriver_iOS.*` |
| Paths, Files-app folders, URLs, clipboard | `src/arch/ArchHooks/ArchHooks_iOS.*` |
| Linked iCloud Drive / Files folders | `src/archutils/iOS/ExternalFolders_iOS.mm` |
| Build | `ios/build.sh`, `.github/workflows/ios-ipa.yml` |

* StepMania's renderer is desktop OpenGL 1.x/2.x. On iOS it runs on
  **gl4es**, which translates it to OpenGL ES 2. On Apple platforms gl4es
  doesn't export the standard `gl*` names, so `ios/gl4es-aliases.txt`
  maps them at link time (`ld -alias_list`). **SDL3** is a separate
  framework, so its own OpenGL ES calls bypass gl4es.
* iOS has no default framebuffer, so `patches/gl4es-ios-main-fbo.diff` lets
  gl4es treat SDL's framebuffer as framebuffer 0.
* The engine draws into the "game area" above the deck through
  `LowLevelWindow::GetOutputViewport()`, a small hook added to the OpenGL
  renderer.
* The same SDL backends build on Linux (`-DWITH_SDL=ON -DWITH_X11=OFF
  -DWITH_FFMPEG=OFF`). There, `SM_FAKE_TOUCH_DECK=1` reserves the deck area
  so the layout code can be tested on a desktop.
* OpenGL ES is deprecated by Apple but still ships in iOS 26/27. SDL 3.4
  provides the UIScene lifecycle that apps built with the iOS 27 SDK need.
