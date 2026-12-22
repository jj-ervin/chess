# Chess Coach for Android

The active development target is the Android app. Flutter renders the board and coaching controls. Stockfish runs through native FFI on the device. Chess rules and game history use Dart. Playing, coaching, and saving work offline.

The first version supports White against four Stockfish skill settings, legal tap-to-move input, all four promotions, turn undo, current-game recovery, up to 50 archived games, PGN copying, and two engine-checked candidate plans with expected replies and board highlights. Coaching uses facts and short engine continuations.

**Copy for ChatGPT** copies the exact FEN, move history, PGN, and engine lines for the current position. If needed, it requests a coaching search first. Paste this packet into ChatGPT for a conversational explanation. Missing engine output is explicitly labeled. Automatic exchange through an MCP connection is a later integration.

## Build

Use Flutter 3.38.5 and JDK 17 with the Android SDK and NDK. From this directory run `bash tool/bootstrap.sh`, then `flutter run` or `flutter build apk --debug --target-platform android-arm64`. The bootstrap command generates Flutter's standard Android runner in this directory while preserving the checked-in Dart application. Windows users can run the equivalent `flutter create --platforms=android --org=com.hblcreativestudios --project-name=chess_coach --no-pub .` and `flutter pub get` commands.

GitHub Actions builds the same runner and publishes `app-debug.apk` and corresponding source together in the `chess-coach-android` artifact. Download and extract the artifact on Android, then open the APK to install the development build. Android may ask you to allow installation from the browser or file manager. This is an ARM64 development build with a debug signature. Store publication and stable release signing are later work.

## Verify

Run `flutter analyze --no-fatal-infos` and `flutter test`. The engine interface supports deterministic controller and widget tests while using the actual native Stockfish plugin in the Android application. Device verification must cover engine startup, automatic Black replies, two coaching lines, suspend/resume, saving across relaunch, undo, and promotion.

White moves are saved before Black searches. An interrupted Black turn resumes on launch or through “Retry Black’s reply”. Input stays disabled during searches. The complete move history is sent to Stockfish for repetition context. Coaching is discarded when the position changes. Coaching searches use full engine strength and a short time budget independently of opponent difficulty.

## Source and licensing

This mobile application is licensed under GPL-3.0-or-later because it links to Stockfish. `LICENSE` and `THIRD_PARTY_NOTICES.md` are bundled in the application. The build artifact includes the mobile source, generated runner, lockfile, and the pinned native engine package source. See the in-app license screen for dependency notices.
