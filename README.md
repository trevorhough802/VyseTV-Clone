# Cinevora

A cross-platform media aggregator. Search for any movie or show, and Cinevora finds playable sources from your TorBox cache, Stremio-compatible addons, or VyseTV-style servers, then plays them in a built-in hardware-accelerated player.

> Status: planning. No app code yet.

## Platforms

| Platform | Status |
| --- | --- |
| Windows | Required |
| Android (phone + TV) | Required |
| macOS | Planned (same codebase) |
| Linux | Planned (same codebase) |
| iOS | Planned (same codebase; sideload/TestFlight) |

## Features

**Finding media**
- TorBox integration: check the TorBox cache for instant streams and add new items to TorBox.
- Stremio addon protocol support: install addons by manifest URL and query their `stream` resources.
- VyseTV-style server sources (protocol to be confirmed).
- One unified search across all enabled sources, with ranking by quality, size and cache status.

**Metadata**
- TMDB for posters, backdrops, cast and crew, seasons and episodes, and trailers.
- Cinemeta / IMDb IDs as the common key between addons and metadata.
- YouTube for trailer playback.
- Cast pages with filmography.

**App**
- Home page with an animated hero carousel that plays trailers in the background.
- Discover page: trending, popular, top rated, by genre, by network or studio.
- Library: save movies and shows, track watched episodes, continue watching.
- Animations and visual effects throughout: shared-element transitions, parallax, blur and glass, hover and focus effects, animated skeleton loaders.

**Player**
- Built-in hardware-accelerated player (D3D11 / MediaCodec / VideoToolbox / VA-API).
- Subtitles (embedded and external), audio track selection, HDR passthrough where supported.
- Resume position synced with the library.

**Discord Rich Presence**
- Shows the current movie or show, season and episode, poster art, and elapsed / remaining time.
- Desktop (Windows, macOS, Linux) via Discord's local IPC. Discord does not offer Rich Presence from Android apps, so this is desktop-only.

## Recommended stack

**Flutter (Dart)** with **[media_kit](https://github.com/media-kit/media-kit)** for playback.

- One codebase builds native apps for Windows, Android, macOS, Linux and iOS.
- media_kit wraps libmpv, giving hardware decoding on every platform and wide codec, container and subtitle support (MKV, HEVC, AV1, ASS/SSA).
- Flutter's rendering engine handles heavy animation well (Impeller), which suits the visual-effects-heavy UI.
- Android TV is supported with D-pad focus handling.

Supporting packages (proposed):
- State: `riverpod`
- Networking: `dio`
- Local storage: `drift` (SQLite) for the library and watch history
- Animations: `flutter_animate`, `rive` / `lottie`
- Trailers: YouTube stream extraction (`youtube_explode_dart`) played through media_kit
- Discord: a Dart Discord IPC client on desktop

Alternatives considered: Electron or Tauri (weak Android story, no first-class native HW player), React Native (Windows support is weaker), Kotlin Multiplatform (Windows UI less mature).

## Project layout (planned)

```
lib/
  core/        # config, networking, storage
  sources/     # torbox, stremio_addons, vysetv
  metadata/    # tmdb, cinemeta, youtube
  features/    # home, discover, search, details, library, player, settings
  platform/    # discord presence, platform channels
```

## Configuration

Users supply their own API keys in Settings (TorBox API key, optional TMDB key). Keys are stored locally and never committed.

## Legal

Cinevora does not host or distribute any content. It is a client for services and addons that the user configures themselves.
