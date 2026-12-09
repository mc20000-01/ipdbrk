# PadStation (iOS) — native build

Native UIKit application for the iPad 4 (iPad3,6, armv7) running iOS 10.3.4.
No `WKWebView` shell: four real tabs built with UIKit.

- **Read** — `SFSafariViewController` links for Kindle Cloud Reader, Libby,
  Project Gutenberg, Open Library, Standard Ebooks, plus the local PadStation
  server. Tap a row to open in-app; tap the (i) button to hand off to Safari.
  **Local Books** downloads EPUB/TXT/MD/HTML from the laptop, parses the EPUB
  archive on-device (no server conversion), and caches the book and its parsed
  chapters for offline reading. Includes chapter navigation, persisted progress
  and font size. **Find** searches Project Gutenberg inside the app (no browser)
  and downloads the EPUB straight into the laptop's `books/` folder. Every book
  shows its catalogue title, author and provider; long-press a row to edit
  them, and the change is written to `books/library.json` so the laptop and the
  iPad always agree. No WebView.
- **Draw** — native pen/touch surface. Strokes ink locally and are batched to
  the PadStation server (`POST /api/pointer`) where they drive the Linux
  pointer. Pen size, send on/off and a live server/queue status are on the
  toolbar. **Input** switches the desktop backend live (virtual pen tablet,
  touchscreen, mouse, X11 XTEST, or log-only) and can move the desktop pointer
  in a small square to prove which backend the apps actually see. **Setup**
  provides 0/90/180/270° rotation, axis inversion, offset/scale calibration, and
  a four-corner wizard that maps the rectangle between four taps to the full
  tablet area. This replaces the Safari drawing page for everyday use.
- **Music** — native mcmusic client. Sign in with a password, a one-time
  pairing code, or Rotur. The token is stored in the Keychain, account profile
  comes from `/api/me`, the library and search use `/api/tracks`, album art uses
  `/api/tracks/<id>/cover`, and streaming uses `AVPlayer` with a Bearer header
  (with an `NSURLSession` download fallback). **Browse** adds albums, artists,
  playlists and liked tracks, with playlist create/rename/delete and
  add-to-playlist actions. Includes a now-playing sheet, seek, next / previous,
  and lock-screen / remote controls, plus background audio.
- **More** — account status and sign-out, a one-time **Pair a device** code,
  editable mcmusic **and PadStation** server URLs, ping checks for both, build
  info, and a **Diagnostics → EPUB parser self-test** that opens the bundled
  sample EPUB through the real on-device parser. Set the PadStation URL to the
  laptop running `padctl`; the Draw tab uses the same setting.
- **Admin** — visible only to `is_admin` accounts. A native server console for
  stats, users (promote/demote/delete), invite codes, download requests and logs,
  scan, metadata/lyrics backfills, devices and listen-along rooms.

Build identity:

- Bundle id: `com.padstation.app`
- Target: iOS 10.3, armv7
- Installs to `/Applications/PadStation.app` (system app via Cydia / dpkg)
- Default PadStation URL: `http://192.168.1.155:8765/` (`PadStationURL`)
- Default mcmusic URL: `https://mcmusic.sdisk.us` (`MCMusicURL`, overridable in
  the More tab)

## Build

GitHub Actions (`.github/workflows/build.yml`) builds a `.deb` with Theos using
the iPhoneOS 10.3 SDK and the Linux iOS toolchain, uploads an artifact, and
creates a release. Trigger manually from the Actions tab or push to `main`.

Version 1.21 adds a **Laptop → Name** field on More → Bluetooth: the laptop
advertises its own name (usually the hostname), so the iPad now only connects to
a peripheral whose advertisement matches that name instead of taking the first
PadStation in range. Version 1.15 fixes the Bluetooth link handshake (the advertisement name is
the laptop hostname, not "PadStation", so it was being ignored) and adds
reconnect-on-launch, real BLE connect/disconnect diagnostics, and
`padctl bt fix` for the Intel btusb autosuspend that drops links after ~2 s.
Version 1.9 adds EPUB metadata and cover thumbnails, and version 1.8 added a Bluetooth LE link (control channel plus a draw fallback)
with its own setup screen under More → Bluetooth. Version 1.7 added in-app
Project Gutenberg search and download, and a shared `books/library.json`
catalogue with editable title/author/provider that the iPad and
`padctl books edit` both use. Version 1.6 made the Draw input a real kernel
input device (virtual pen, touchscreen or mouse), added the Draw → Input
switcher and pointer test, and fixed the `input_event` packing that made
injected strokes unusable. Version 1.5 added a bundled EPUB parser self-test, passwordless
pairing-code and Rotur sign-in, and playlist create/rename/delete plus
add-to-playlist in Browse. Version 1.4 added on-device EPUB parsing with an
offline book cache, the four-corner Draw calibration wizard, mcmusic account
profiles, Browse (albums/artists/playlists/likes), and the administrator
console. Version 1.3 introduced the native local-book reader and basic Draw
rotation/calibration.

Local build (Linux):

```
make THEOS=/tmp/opencode/theos-main package FINALPACKAGE=1 DEBUG=0
```

`-Wl,-U,_objc_msgSend_stret` is required for armv7 against the 10.3 SDK.

## Pen / drawing

The iPad 4 has no Apple Pencil. A capacitive stylus is delivered as a normal
**direct touch**, so there is no real pressure, tilt or eraser data. The app
forwards `tool` (`pen` for `UITouchTypeStylus`, otherwise `finger`) and
`pressure` (`force / maximumPossibleForce`, or 1.0 when the hardware reports
none) so a future pen-capable device or backend can use them, but on this iPad
both are effectively finger input. Ink width is a local brush size, not
pressure.

Pointer flow:

1. Safari drawing page (`padstation/static/app.js`) → WebSocket `/ws`; or
   native Draw tab → batched `POST /api/pointer` (`{"events":[...]}`).
2. `padstation/server.py` creates a real kernel input device under
   `/dev/uinput` so **every** libinput/XInput client (X11, Wayland, games,
   remote desktop) sees the iPad as a pen tablet, touchscreen or absolute
   mouse. X11 XTEST stays available as a no-root fallback, but only reaches
   X11/XWayland clients; log-only mode records strokes without injecting.
3. `BTN_TOOL_PEN` / `BTN_TOOL_RUBBER`, `BTN_TOUCH` and absolute pressure are
   emitted for the pen profile, MT protocol B for the touch profile, and
   `BTN_LEFT` for the mouse profile. The device names are `PadStation Pen`,
   `PadStation Touch` and `PadStation Pointer`; the server releases a stuck
   button after 15 s of inactivity.

### Choosing and installing the input device

`/dev/uinput` is root-only by default. Install the udev rule once (it needs a
password), then the user service can create the device and the choice is
remembered across restarts:

```
sudo ./padstation/padctl input install
./padstation/padctl input status
./padstation/padctl input set pen      # or touch / mouse / xtest / log
./padstation/padctl input test         # move the pointer in a small square
```

On the iPad the same switcher is under **Draw → Input**; the status line shows
the active backend, the kernel device node and any reason a backend is
unavailable. `GET /api/state` and `POST /api/pointer/mode` expose the same
information to other clients.

The virtual devices need a kernel that actually provides `/dev/uinput`
(`CONFIG_INPUT_UINPUT`, module `uinput`). When `/proc/misc` has no `uinput`
entry the switcher reports "this kernel has no uinput device" and only XTEST
(and Bluetooth) remain.

## Bluetooth LE link

`padstation/bt.py` runs a BlueZ GATT peripheral so the iPad can control
PadStation and send strokes without Wi-Fi or USB:

```
padctl bt on        # enable the user service (advertises as PadStation)
padctl bt status    # adapter, service UUIDs, active pointer backend
padctl bt off
padctl bt fix       # print the root steps that stop btusb autosuspend
```

- `control` characteristic (read/write/notify): JSON commands `ping`, `state`,
  `mode` (`{"cmd":"mode","mode":"pen"}`), `library`, `search`. Replies are
  the same JSON the HTTP API returns.
- `pointer` characteristic (write without response): binary batches,
  `count` then 8 bytes per event (type, tool, pressure, flags, x, y), decoded
  into `POST /api/pointer`, so the same backend and calibration apply.
- The app side is `PSBluetoothLink` (CoreBluetooth central). More → Bluetooth
  scans/connects and has a **Send Draw over Bluetooth** switch; while it is on
  and connected, Draw strokes go over BLE and fall back to HTTP when the link
  drops. The app reconnects by itself when it comes back to the foreground.
  BLE is a fallback: connection interval and small MTUs make it slower
  than Wi-Fi for drawing.
- `padctl bt fix` reports whether Intel `btusb` autosuspend is on. With it on,
  AX200/AX201 controllers drop the BLE link 1-2 s after connecting (the iPad
  shows "Unknown error" while the app keeps rescanning). The printed commands
  disable it; they need root and a Bluetooth restart.

## Local books and offline cache

The native reader lists `GET /books/` and downloads the original file from
`GET /books/<file>`. EPUBs are unpacked and parsed on the iPad (ZIP central
directory + zlib inflate, OPF/NCX metadata, XHTML-to-text); TXT, Markdown and
HTML are decoded locally. Parsed chapters and the original source are cached in
Application Support under `PadStation/Books`, keyed per book, and the library
list is cached too. Reopening a book uses the cache first; if the laptop is
unreachable, cached books still open and the reader shows an **Offline copy**
prompt. Books not opened at least once while online are marked *Not saved*.
Books stay on the laptop in the `books/` folder; use `padctl books push` to add
them.

### Shared book catalogue

`books/library.json` is the source of truth for title, author and provider
(file name, size and format come from disk). The iPad library screen and the
terminal edit the same file, so a rename made either place is visible
everywhere on the next load:

```
padctl books list
padctl books edit A_Tale_of_Two_Cities_-_gutenberg_98.epub \
    --title "A Tale of Two Cities" --author "Charles Dickens" --provider "Project Gutenberg"
padctl books search dickens
padctl books add 98 "A Tale of Two Cities" "Charles Dickens"
```

`GET /books/` merges the catalogue into the listing the app already uses,
`GET /api/library` returns the raw catalogue with a revision counter,
`POST /api/library/update` edits one entry, `GET /api/library/search` queries
Project Gutenberg's OPDS feed, and `POST /api/library/download` saves the EPUB
into `books/` and catalogues it.

## Passwordless mcmusic sign-in

- **Pairing code:** on an already signed-in device, open More → Pair a device
  (`POST /api/devices/code`). On this iPad, sign in with **Pair with a code**
  (`POST /api/devices/claim`). Codes are one-use and expire after five minutes.
- **Rotur:** **Sign in with Rotur** opens
  `/api/auth/rotur/authorize?app=1&device_hash=...` in Safari. The server's
  callback redirects to `mcmusic://oauth?token=...`; PadStation registers that
  URL scheme, stores the device token in the Keychain, and refreshes `/api/me`.
  New Rotur identities still need a valid friend/invite code on the server.

## Reader self-test

`ipdbrk/Resources/PadStationSelfTest.epub` is a tiny real EPUB with an OPF
spine, NCX chapter titles, two XHTML chapters and a known sentinel. More →
Diagnostics → **EPUB parser self-test** runs it through the same `PSBookParser`
used by the reader and reports title, chapter count, character count and
elapsed time. The sample can be regenerated with
`python3 tests/make_self_test_epub.py`.

## Tests

```
./tests/run.sh
```

This runs stdlib `unittest` coverage for `patch.sh` and the batched
`/api/pointer` endpoint. The pointer tests start a temporary server with
`PADSTATION_POINTER=log`, so they never move the real desktop pointer. The patch
tests use the h3lix RC6 IPAs in the repo and only write to temp directories.

## Test hooks

Launch with environment variables via `idevicedebug`:

- `PADSTATION_TAB=read|draw|music|more` — preselect a tab
- `PADSTATION_SELFTEST=1` — run the bundled EPUB parser self-test at launch and
  print the result with `NSLog`
- `MCM_BASE=https://mcmusic.sdisk.us` — override API base URL
- `MCM_TOKEN=mcd_...` — inject a session token for UI testing

See `PROMPT-native-mcmusic.md` for a standalone spec to rebuild the mcmusic
client from scratch. The server source is available in the sibling `mcmusic/`
checkout; the live API index is `GET /api/docs`. Admin support follows
`/api/admin/*` and is only exposed when `/api/me` reports `is_admin: true`.

## Jailbreak patch safety

`patch.sh` still applies the original h3lix RC6 edits, but verifies the armv7
Mach-O and the exact byte patterns/offsets before writing. It refuses unknown
builds unless `--force`, refuses unexpected byte changes, and can verify
without touching anything:

```
./patch.sh --check  h3lix-RC6.ipa
./patch.sh --verify h3lix-RC6-patched.ipa
./padstation/padctl jailbreak --verify
```

`padctl jailbreak` rebuilds a missing/stale patched IPA from `h3lix-RC6.ipa`,
verifies it, then signs and installs. It does not add a new exploit.

## Sideloading as a system-app upgrade

PadStation installs to `/Applications/PadStation.app`, so an IPA upgrade over USB
must carry the system-app upgrade entitlements. `entitlements.plist` in the repo
root contains them. Sign and install with:

```
ldid -Sentitlements.plist Payload/PadStation.app/PadStation
ideviceinstaller install PadStation.ipa
```

Without `com.apple.private.mobileinstall.upgrade-enabled` and
`com.apple.private.security.container-required`, installd fails with
"System app upgrade is missing upgrade entitlement". The normal Cydia/deb
upgrade path does not need these.
