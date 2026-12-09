# Prompt: native mcmusic client for iPad 4 (iOS 10.3.4)

Build a **native UIKit application** (no `WKWebView`, no SwiftUI, no React
Native) that is a real client for my self-hosted **mcmusic** server. Target the
iPad 4 (iPad3,6), armv7, iOS 10.3.4. Build with Theos + clang and the iPhoneOS
10.3 SDK.

## Deliverable

A `.app` / `.deb` (bundle id e.g. `dev.mcmusic.legacy`) installable on iOS 10.3.4
armv7, written in Objective-C with ARC. It must compile with
`-Wl,-U,_objc_msgSend_stret` linked in (the 10.3 SDK's `libobjc.A.tbd` omits it).

## Server + API

Base URL: `https://mcmusic.sdisk.us` (must be user-editable in Settings and
persisted in `NSUserDefaults`). Accept self-signed/local HTTP; set
`NSAllowsArbitraryLoads = true`.

- `GET /health` and `GET /api/ping` — public liveness check.
- `POST /api/auth/app/login` with JSON body
  `{"username" or "email": "...", "password": "...", "device": "...", "device_hash": "..."}`
  returns `{"token": "mcd_...", ...}`. `device_hash` can be a persisted random
  UUID (`identifierForVendor`). Store the token in the **Keychain** (fallback to
  `NSUserDefaults` only if Keychain fails).
- Authenticated requests use `Authorization: Bearer mcd_...`.
- `GET /api/tracks?limit=2000&offset=0&q=<search>` returns
  `{"tracks": [...]}`. Track keys include `id`, `title`, `artist`, `album`,
  `track_no`, `genre`, `year`, `duration`, `liked`, `explicit`.
- `GET /api/tracks/<id>/cover` — album art.
- `GET /api/tracks/<id>/stream` — audio bytes; supports HTTP `Range`; requires
  the Bearer header. Set `AVURLAssetHTTPHeaderFieldsKey` on the `AVURLAsset`
  options so `AVPlayer` streams with auth. If streaming fails, fall back to
  `NSURLSessionDownloadTask` + local file playback.
- `POST /api/auth/app/logout` — sign out; clear Keychain.

Some endpoints (`/api/tracks`, `/api/search`, `/api/albums`) return **401**
without a token; `/api/public/listening` and `/api/public/now/<user>` are
public but may be empty.

## Screens

1. **Login** — username/email + password fields, Sign In button, spinner, inline
   error, server status (hit `/api/ping`), and editable server URL. Remember the
   last username. Never log the password.
2. **Library** — `UITableView` of tracks with album art, title, artist — album,
   and duration; pull-to-refresh; search bar (debounced, `q=` param); highlight
   the currently playing row. Tap a track to play it with the whole list as the
   queue.
3. **Now Playing** — modal/form-sheet with large cover art, title/artist/album,
   seek slider with elapsed/remaining time, play/pause, previous, next. Use
   `AVPlayer` periodic time observers. Register
   `MPRemoteCommandCenter` handlers and update `MPNowPlayingInfoCenter`.
   Enable background audio (`UIBackgroundModes = [audio]`) with an appropriate
   `AVAudioSession` category.
4. **Settings/More** — account status, sign out (confirm), edit mcmusic base URL,
   ping mcmusic (`/api/ping`) and the optional local PadStation server, version
   and device info.

## iOS 10.3 / armv7 constraints

- No `UIFont` SF Symbols (introduced later); use text glyphs or draw icons.
- No `SFSafariViewController`-only assumptions for auth flows; mcmusic is native.
- Use `UINavigationBar`/`UITabBar` with `UIBarStyleBlack` and a dark palette.
- `NSURLSession`, `AVFoundation`, `MediaPlayer`, `Security` are available.
- Support all orientations; `UIRequiresFullScreen = true`.

## Acceptance checks

- Launches on iPad 4 / iOS 10.3.4 without crashing.
- Logs in against the real server and lists real tracks with covers.
- Streams audio through `AVPlayer` with the Bearer header (verify via server
  logs / `now playing` info), including seeking.
- Survives backgrounding while audio plays.
- Sign-out clears the saved token and returns to Login.

## Build notes

- Theos target `iphone:clang:10.3:10.3`, `ARCHS := armv7`.
- Frameworks: `UIKit Foundation CoreGraphics QuartzCore AVFoundation MediaPlayer SafariServices Security`.
- `PadStation_CFLAGS := -fobjc-arc -fblocks -Wall`.
- `PadStation_LDFLAGS := -Wl,-U,_objc_msgSend_stret`.
- Package with `make THEOS=<theos> package FINALPACKAGE=1 DEBUG=0`.
- Sign the `.ipa` with `ldid -S<ents.plist>` (entitlements need
  `application-identifier`, `com.apple.developer.team-identifier`,
  `get-task-allow`, `keychain-access-groups`) and install via AppSync.
