# PadStation (iOS)

Native iOS application that wraps the PadStation web UI (launcher / drawing
tablet / reader) in a fullscreen `WKWebView`. Built for the iPad 4 (iPad3,6,
armv7) running iOS 10.3.4.

- Bundle id: `com.padstation.app`
- Target: iOS 10.3, armv7
- Installs to `/Applications/PadStation.app` (system app via Cydia / dpkg)
- Default URL: `http://192.168.1.155:8765/` (override via `PadStationURL` in `Info.plist`)

## Build

GitHub Actions (`.github/workflows/build.yml`) builds a `.deb` with Theos using
the iPhoneOS 10.3 SDK and the Linux iOS toolchain, uploads an artifact, and
creates a release. Trigger manually from the Actions tab or push to `main`.
