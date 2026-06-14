<p align="center">
  <img src="assets/icon.png" alt="Havok" width="160" />
</p>

<h1 align="center">Havok</h1>

<p align="center">
  A Discord-style <a href="https://matrix.org">Matrix</a> client with voice, video, and screen share.<br/>
  Built with Flutter. Currently available on Linux and Windows.
</p>

<p align="center">
  <strong>Version 0.1</strong> · <a href="LICENSE">GPL-3.0</a>
</p>


<p align="center">
  <img src="docs/screenshots/main.png" alt="Main view" width="800" />
</p>

## About

Havok uses the [Matrix Dart SDK](https://pub.dev/packages/matrix) for messaging and [LiveKit](https://livekit.io/) (via `livekit_client`) for real-time voice/video. Your homeserver needs to advertise a LiveKit service URL via `.well-known/matrix/client` (`org.matrix.msc4143.rtc_foci`) for voice rooms to work.

## Features

- **Discord-style layout** — server list, channel sidebar, chat, and member list in one window.
- **Matrix messaging** — text, images, replies, threads, end-to-end encryption.
- **Voice channels** — low-latency voice rooms over LiveKit, with per-user volume sliders, local mute-others, deafen, and a noise gate.
- **Video & screen share** — opt-in screen subscription with sound source isolation.
- **Soundboard** — upload short clips, play them into a voice channel for everyone to hear. Server-side enforced size/concurrency/rate limits; receiver-side ffmpeg transcoding so any common audio format works.
- **GIF picker** — Giphy-powered (optional; bring your own API key or bake on in at build time).
- **Cross-platform** — Linux, Desktop. Upcoming support for mobile.

## Install (Linux)

One-liner — clones the source, builds a release, and installs it into your user environment:

```bash
curl -fsSL https://raw.githubusercontent.com/HamzaKarh/Havok/master/bootstrap.sh | bash
```

### Manual install

```bash
git clone https://github.com/HamzaKarh/Havok.git
cd Havok
./install.sh
```

### Uninstall

```bash
./install.sh --uninstall
# or, if you used the bootstrap:
~/.local/src/havok/install.sh --uninstall
```

### What gets installed where

| | Path |
|---|---|
| App bundle | `~/.local/share/havok/` |
| Launcher | `~/.local/bin/havok` (symlink) |
| Icon | `~/.local/share/icons/hicolor/512x512/apps/dev.hamzakarhat.havok.png` |
| Desktop entry | `~/.local/share/applications/dev.hamzakarhat.havok.desktop` |

## Install (Windows)

From a PowerShell prompt in the cloned repo:

```powershell
.\install.ps1
```

If PowerShell refuses to run the script, allow user scripts once:

```powershell
Set-ExecutionPolicy -Scope CurrentUser -ExecutionPolicy RemoteSigned
```

Uninstall:

```powershell
.\install.ps1 -Uninstall
```

Soundboard transcoding uses ffmpeg. To bundle it with the build, run `.\scripts\fetch_ffmpeg_windows.ps1` before `install.ps1`. Otherwise Havok falls back to `ffmpeg` on `PATH` if present.

### What gets installed where (Windows)

| | Path |
|---|---|
| App bundle | `%LOCALAPPDATA%\Programs\Havok\` |
| Start Menu shortcut | `%APPDATA%\Microsoft\Windows\Start Menu\Programs\Havok.lnk` |
| Uninstall entry | `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\Havok` |

## Requirements

- [Flutter SDK](https://docs.flutter.dev/get-started/install) `^3.10.8`
- **Linux:** a C++ toolchain + GTK 3 development headers (`build-essential`, `libgtk-3-dev`, `clang`, `cmake`, `ninja-build`, `pkg-config` on Debian/Ubuntu); X11 or Wayland
- **Windows:** Visual Studio 2022 with the "Desktop development with C++" workload

## Building from source

```bash
flutter pub get
flutter run -d linux     # or: flutter run -d windows
```

To bake in a Giphy API key so end users don't have to enter their own:

```bash
flutter run -d linux --dart-define=GIPHY_API_KEY=your_giphy_key
```

Without the key, the GIF picker is disabled until the user enters one under **User Settings → Integrations**.

## Other platforms

- **Android / iOS / macOS** — Flutter project scaffolding exists but these builds are untested for public consumption.

## License

GPL-3.0. See [LICENSE](LICENSE).

## Dependency notes

Havok pins two upstream packages to forks under `dependency_overrides` in `pubspec.yaml`. Both are fetched over HTTPS from GitHub during `flutter pub get` — no auth required.

### `flutter_webrtc` → [HamzaKarh/flutter-webrtc](https://github.com/HamzaKarh/flutter-webrtc)

Fork of [flutter-webrtc/flutter-webrtc](https://github.com/flutter-webrtc/flutter-webrtc). Carries patches that haven't landed upstream — primarily around audio capture behaviour on Linux and screen-share track lifecycle. See the fork's README for the specific divergence.

### `livekit_client` → [HamzaKarh/client-sdk-flutter](https://github.com/HamzaKarh/client-sdk-flutter)

Fork of [livekit/client-sdk-flutter](https://github.com/livekit/client-sdk-flutter). Adds a native noise gate, a downmix path used by the soundboard, and a few quality-of-life hooks. See the fork's README for the specific divergence.
