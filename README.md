# Cinevora

A cross-platform media aggregator. Search for any movie or show, and Cinevora finds playable sources from your TorBox cache, Stremio-compatible addons, or VyseTV-style servers, then plays them in a built-in hardware-accelerated player.

> Status: milestone 1 (app shell, metadata, home hero with trailers, discover, search, details, cast, library). Stream sources, the full player and Discord presence are next.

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

## Roadmap

| Milestone | Scope | Status |
| --- | --- | --- |
| 1 | Scaffold, navigation, theme and effects, TMDB + Cinemeta metadata, home hero with autoplaying trailers, Discover, Search, Details with cast and episodes, person pages, Library, Settings | Done |
| 2 | Stream sources: TorBox cache checks and resolving, Stremio addon manager and `stream` resource, ranked source picker | Done |
| 3 | Full player: custom controls, subtitles, audio tracks, resume, watch history, continue watching | Done |
| 4 | Discord Rich Presence on desktop | Done |
| 5 | VyseTV/Nuvio-style JavaScript plugin repositories, clickable genres, sorting everywhere, richer hero | Done |
| 6 | UI polish and animation pass, Android TV polish | Next |

## Getting started

Requires Flutter 3.50 or newer.

```sh
flutter pub get
flutter run -d windows        # or: -d <android device>, -d macos, -d linux
```

Linux also needs `libmpv-dev` (Ubuntu/Debian: `sudo apt install libmpv-dev`).

The app works with no keys at all: without a TMDB key it uses Cinemeta for metadata. To use TMDB, paste a v3 API key or v4 read access token in **Settings**, or bake one into a personal build:

```sh
flutter run --dart-define=TMDB_KEY=your_key
```

## Downloads

Every push to `main` publishes a new [GitHub Release](../../releases/latest) with builds for Windows (`Cinevora-Setup.exe` installer or portable zip), Android (APK, phone and TV), macOS (unsigned zip), Linux (tar.gz) and iOS (unsigned IPA for sideloading). Pull requests are checked by the **Build** workflow.

### Stable Android signing (one-time setup)

Without signing secrets, each release's APK is signed with a throwaway key, so a new APK won't install over the old one. To fix that, create a keystore once and add four repository secrets (**Settings > Secrets and variables > Actions**):

```sh
keytool -genkeypair -v -keystore cinevora.jks -alias cinevora -keyalg RSA -keysize 2048 -validity 10000
base64 -w0 cinevora.jks   # macOS: base64 -i cinevora.jks
```

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | the base64 output |
| `ANDROID_KEYSTORE_PASSWORD` | the keystore password |
| `ANDROID_KEY_ALIAS` | `cinevora` |
| `ANDROID_KEY_PASSWORD` | the key password |

Keep `cinevora.jks` somewhere safe and out of the repo.

## Auto-updates

Installed builds check GitHub Releases a few seconds after launch. When a
newer `build.N` is published they download and install it on their own
(Settings → Updates can turn this off or check by hand):

- Windows: runs `Cinevora-Setup.exe` silently and relaunches; the portable
  zip copies new files over itself after closing.
- Linux and macOS: replace the app in place and relaunch.
- Android: downloads the universal APK and opens the system installer. This
  needs every release signed with the same key. For testing, releases are
  signed with the shared key in `android/app/testing-signing.jks`; it is
  public, so set up the signing secrets below before a production release
  (Android will then need one manual reinstall, because the key changes).
- iOS: opens the release page.

## Plugin repositories (fallback HTTP streams)

Settings → Plugin repositories accepts repositories made for Nuvio and
VyseTV: a `manifest.json` listing provider scripts that export
`getStreams(tmdbId, mediaType, season, episode)`. Paste a GitHub repo URL or
the manifest URL, then switch providers on or off. Their direct HTTP streams
appear in the source list next to addon results and need no debrid account.
Cinevora ships no providers.

Scripts run in an embedded QuickJS engine (JavaScriptCore on Apple) via
`flutter_js`. `fetch` and timers are bridged to Dart; `URL`, `atob`/`btoa`,
`Buffer`, `cheerio-without-node-native` and `crypto-js` come from
`assets/js/plugin_runtime.js`, built with:

```sh
cd tool/plugin_runtime && npm install && npm run build
```

## Discord Rich Presence

On Windows, macOS and Linux, Cinevora shows what you're watching in your Discord status: title, season and episode, poster, and a live progress bar. It needs a Discord application ID (the app's name is what Discord shows, e.g. "Watching Cinevora"):

1. Create an application named **Cinevora** at https://discord.com/developers/applications and copy its **Application ID**.
2. Either paste it in **Settings > Discord**, or set it once for all release builds as a repository variable named `DISCORD_CLIENT_ID` (**Settings > Secrets and variables > Actions > Variables**).

## Project layout

```
lib/
  core/        # settings, theme, router
  metadata/    # TMDB + Cinemeta clients behind one interface, YouTube trailers
  features/    # shell, home, discover, search, details, person, library, settings
  widgets/     # cards, rows, glass, glow buttons, skeletons, player controls
  sources/     # (milestone 2) torbox, stremio addons, vysetv
  platform/    # (milestone 4) discord presence
```

## Configuration

Users supply their own API keys in Settings (TorBox API key, optional TMDB key). Keys are stored locally and never committed.

## Legal

Cinevora does not host or distribute any content. It is a client for services and addons that the user configures themselves.
