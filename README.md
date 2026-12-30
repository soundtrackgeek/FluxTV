# FluxTV

A fast IPTV player built on a **shared Rust core**, with native front ends per platform.

```
                 ┌─────────────────────────────┐
                 │      Shared Rust core       │
                 │  crates/fluxtv-core         │
                 │  M3U / XMLTV parsing        │
                 │  Xtream API client          │
                 │  Channel models, search     │
                 │  Favorites / history        │
                 │  EPG processing, SQLite     │
                 └──────────────┬──────────────┘
                ┌───────────────┴───────────────┐
      ┌─────────▼─────────┐           ┌─────────▼─────────┐
      │ Windows           │           │ Apple             │
      │ Tauri 2 + React/TS│           │ SwiftUI + AVKit   │
      │ apps/windows      │           │ iOS, iPadOS, tvOS │
      │                   │           │ apps/apple        │
      └───────────────────┘           │ via crates/       │
                                      │   fluxtv-ffi      │
                                      │ (UniFFI + local   │
                                      │  HLS server)      │
                                      └───────────────────┘
```

## Features (Windows)

- **Providers**: Xtream Codes (server + username + password) and plain M3U/M3U8 playlists with an optional XMLTV guide URL.
  Pasting an Xtream `get.php?username=…&password=…` link is detected automatically and upgraded to the Xtream API.
- **Windows Credential Manager** stores Xtream passwords, M3U playlist URLs and explicit or
  playlist-discovered guide URLs. Existing source credentials migrate automatically on upgrade.
- **Live TV** with categories (filterable), a virtualized channel list that handles 50,000+ channels, and live
  "now playing" info with progress bars.
- **Countries**: search for a country, mark it as a favorite, and open it to see all its live TV and movie
  categories in one place. Countries are worked out from the category titles (`UK| SPORTS`, `NORWAY HD & HEVC`,
  `AR| EGYPT`), including prefixes that aren't ISO codes. Categories that fit no country stay in the normal list.
- **Movies (VOD)** from Xtream providers, with seeking.
- **Fast search** across all channels (~20 ms for 55k names). Matching ignores case, accents and the
  superscript tags providers love (`ᴴᴰ`, `ᴿᴬᵂ`, `ᵁᴴᴰ`), so `nrk1 raw` finds `GOLD| NRK1 ᴿᴬᵂ`.
- **TV guide (EPG)**: now/next in the list, programme details and "up next" for the playing channel, and a
  guide grid for any category or your favorites, with a day picker, **Now**, and **jump to time**.
  Scroll horizontally to extend the timeline; only visible rows and the nearby time range are loaded.
  Sports, news and films have category colors. Use arrow keys to move through the grid and Enter for details.
  Channels without an EPG id are matched to the guide by name (thousands of extra channels get guide data).
- **Favorites** and **recently watched**, preserved across playlist refreshes.
- **Built-in libmpv player**, with bundled LGPL decoders for AC-3, E-AC-3, DTS, AAC and MP3 audio,
  H.264/HEVC/MPEG-2 video, and MPEG-TS, MP4 and MKV containers. Hardware video decoding is automatic
  where available. Includes audio/subtitle track selection, movie seeking, reconnect and stall recovery,
  fullscreen, a floating mini-player while browsing the guide or settings, and channel zapping;
  no Windows codec pack or external player is required.
- **External player** fallback (mpv or VLC, auto-detected, or a custom path) for anything the built-in player
  can't handle.
- **Single-connection friendly**: switching channels closes the previous upstream connection *before* opening
  the next, so accounts limited to one connection don't get rejected.
- **Faster live startup**: libmpv uses a short initial cache wait and one second of stream analysis,
  then restores its normal rebuffering wait. Reconnects allow normal analysis for unusual streams.
- Credentials never reach the web UI: playback goes through a local proxy on `127.0.0.1` with random per-session URLs.
- Catalog and guide are cached in SQLite and refreshed in the background when stale (channels: 24 h, guide: 12 h).
- If a provider returns an empty catalog, no live channels or an empty guide, FluxTV reports the failed refresh and
  keeps the cached data. If only movies or series are missing, it keeps those and updates the rest.

Native codec, control and packaging checks are recorded in
[Windows player validation](docs/windows-player-validation.md).

### Keyboard shortcuts

| Key | Action |
| --- | --- |
| `F` / double-click | Toggle fullscreen |
| `Esc` | Exit fullscreen |
| `Space` | Pause / resume |
| `M` | Mute |
| `PgUp` / `PgDn` | Previous / next channel (`↑` / `↓` in fullscreen) |
| `Ctrl+K` or `/` | Search |
| `←` / `→` / `↑` / `↓` in the guide | Move between programmes and channels |
| `Enter` on a guide programme | Open programme details |

## Features (iPhone, iPad and Apple TV)

The Apple apps share the Rust core through UniFFI (`crates/fluxtv-ffi`) and play everything with
AVPlayer, so they get the system player UI, Picture in Picture, AirPlay and the Apple TV remote for free.

- **Providers**: Xtream Codes and M3U playlists, validated with the provider before saving.
- **Accounts live in the Keychain** (never in the database). They are iCloud Keychain items, so an
  account added on iPhone also appears on Apple TV, where typing a password with the remote is painful.
- **Live TV** by category, favorites and recently watched, with now-playing info and progress bars.
- **Countries**: a tab on Apple TV, and a row at the top of Live TV on iPhone and iPad. Search for a country,
  open it to see all its live TV and movie categories, and press and hold it to keep it in favorites at the top.
- **Provider HLS first**: Xtream live channels open the provider's own `.m3u8` playlist in AVPlayer,
  because many panels serve it even when they advertise only `ts`. If it fails or shows no picture
  within 15 seconds, FluxTV switches to the local MPEG-TS relay below. After that, it uses the
  relay for that account for the rest of the session.
- **Live stream recovery**: if a live channel freezes or drops, FluxTV reopens it automatically and
  shows an error only after five failed attempts. On Apple TV, returning to the app reopens the channel live.
- **Live MPEG-TS works on AVPlayer**: many Xtream accounts only allow the `ts` output format, which
  AVPlayer cannot play. The core repackages the stream into keyframe-aligned HLS segments on a local
  server (`127.0.0.1`, random per-session URLs) without transcoding. DVB AC-3/E-AC-3 audio is relabelled
  so Apple's demuxer accepts it, dropped connections reconnect automatically, and a paused player
  releases the upstream connection after 30 seconds and resumes transparently.
- **Single-connection friendly**: the previous upstream connection is closed before the next opens,
  so channel zapping works on accounts limited to one connection.
- **Live playback buffering**: the local HLS server waits for six or more segments covering at
  least three target durations. AVPlayer manages buffering and resumes when media is available.
  Longer provider keyframe intervals can take longer to start.
- **Provider refusals**: if a live stream returns HTTP 403 and the provider confirms all permitted
  streams are in use, FluxTV asks you to stop playback in another app or on another device.
- **Movies** with seeking: MP4 files are passed through; movies stored as MPEG-TS are served as a
  seekable HLS VOD playlist. Matroska (MKV) movies are not playable yet and say so.
- **Search** (same ranking as Windows) and **TV guide grid** with day/time navigation, **Now**, category
  colors, programme details and "watch". The timeline extends while scrolling; lazy rows load programmes
  around the viewport, with no 250-channel cap. Apple TV uses native remote focus between channels and programmes.
- **iPhone**: video with channel info, now/next and a channel switcher in portrait; full screen in
  landscape. Background audio and Picture in Picture. iPad gets a sidebar.
- **Resume movies** where you left off. Posters show the progress; press and hold one to play from the beginning.
- **Apple TV**: a **Home** tab with unfinished movies, what is on now in your favorites, and recent channels.
  The native full-screen player flips channels with the remote; swipe down for a **Channels** tab with what is
  on now. Last, previous and next channel and favorite actions are in the transport bar.
- Catalog and guide are cached in SQLite (on Apple TV in the purgeable cache directory; favorites are
  backed up to user defaults so they survive a purge).

## Repository layout

```
Cargo.toml                 Cargo workspace
crates/fluxtv-core/        Shared, platform-independent Rust core
  src/m3u.rs               M3U / M3U Plus parser
  src/xmltv.rs             Streaming XMLTV parser (gzip aware)
  src/xtream.rs            Xtream Codes API client
  src/country.rs           Groups provider categories by country
  src/search.rs            Normalization and ranked search
  src/store.rs             SQLite cache: catalog, EPG, favorites, history, settings
  src/library.rs           FluxCore façade: add/refresh sources, stream URLs
  src/hls.rs               MPEG-TS → HLS segmenter and playlists (Apple playback)
  examples/probe.rs        End-to-end smoke test against a real provider
crates/fluxtv-ffi/         UniFFI bindings for the Apple apps
  src/lib.rs               FluxEngine: the API Swift calls
  src/media.rs             Local media server: live HLS, TS movies as HLS VOD, MP4 pass-through
  examples/live_check.rs   Play a channel or movie through the engine and print the local URL
apps/windows/              Windows app (Tauri 2 + React + TypeScript)
  src/                     React UI
  src-tauri/src/proxy.rs   Local stream proxy (single upstream connection)
  src-tauri/src/commands.rs Tauri commands used by the UI
  src-tauri/src/external.rs mpv / VLC detection and launch
  src/hooks/useMpv.ts       Native player lifecycle, events, controls and video layout
  scripts/setup-mpv.mjs     Pinned LGPL runtime download and checksum verification
apps/apple/                iOS / iPadOS / tvOS app (SwiftUI)
  FluxTV.xcodeproj         Targets "FluxTV iOS", "FluxTV tvOS" and FluxTVTests
  FluxTV/App/              App model, Keychain account store
  FluxTV/Views/            Live TV, movies, guide, search, settings, account form
  FluxTV/Player/           AVPlayer / AVPlayerViewController (PiP, tvOS transport bar)
  FluxTV/Core/FFI/         Generated Swift bindings (regenerated by the build)
  scripts/build-rust.sh    Xcode build phase: builds the Rust library and bindings
  scripts/make-icons.swift Renders the iOS icon and tvOS layered icons / top shelf images
  ci_scripts/              Xcode Cloud: installs Rust
```

## Getting started (Windows)

Prerequisites:

- [Rust](https://rustup.rs) (stable, MSVC toolchain) and the Visual Studio C++ Build Tools
- [Node.js](https://nodejs.org) 22.12+ and [pnpm](https://pnpm.io) 8 (the lockfile uses format 6)
- WebView2 runtime (preinstalled on Windows 11)
- Optional: [mpv](https://mpv.io) or [VLC](https://www.videolan.org) as an external player

```bash
cd apps/windows
pnpm install
pnpm setup:mpv
pnpm tauri dev
```

Build an installer (NSIS and MSI in `target/release/bundle/`):

```bash
cd apps/windows
pnpm tauri build
```

`pnpm setup:mpv` downloads pinned, SHA-256-verified LGPL builds of `libmpv-2.dll` and
`libmpv-wrapper.dll` into the ignored `src-tauri/lib/` directory. The `pnpm tauri` command also
runs setup automatically; subsequent runs verify and reuse the DLLs and license notices. Setup needs internet access;
installed apps include the libraries and play offline/local media without downloading codecs.
The default architecture follows Node.js (`x64` or `arm64`); when cross-building, run
`pnpm setup:mpv x86_64` or `pnpm setup:mpv aarch64` and invoke `pnpm exec tauri build --target …`
to keep that selection. Direct Cargo builds require setup and a frontend build first.
The upstream host prunes older archives. When a download returns HTTP 404, update the architecture
pins in `apps/windows/scripts/mpv-runtime.json` and the corresponding source references in the third-party notices.

Both installers bundle `lib/` beside FluxTV.exe; the build also copies DLLs for development runs.
The player libraries remain replaceable. See [third-party notices](apps/windows/scripts/THIRD-PARTY.md)
for licenses, source references and redistribution requirements.

Native player state uses observed-property events. The IPC grants only the commands the player
needs; see [player permissions](apps/windows/src-tauri/capabilities/README.md) before extending it.

On first launch, add your provider. Catalogs, favorites and settings are stored in
`%APPDATA%\com.fluxtv.app\fluxtv.db`. Source passwords and playlist/guide URLs are stored as generic
credentials under `com.fluxtv.app` in **Windows Credential Manager**, for the current Windows user.

On upgrade, FluxTV moves existing source secrets into Credential Manager, verifies them, clears their
SQLite fields and removes leftover copies from the database's free pages and WAL. If credential storage
fails, the app stops with an error and keeps unmigrated values for a retry. New saves never fall back to
plaintext. Editing or deleting a provider replaces or removes its credentials; interrupted cleanup is
retried on the next launch. Copying the database to another PC does not transfer these secrets: add the
provider again on that PC. Individual M3U channel URLs remain part of the local catalog cache.

## Getting started (iOS, iPadOS, tvOS)

Prerequisites:

- macOS with Xcode 26 or later
- [Rust](https://rustup.rs) (stable). The build adds the Apple targets it needs automatically, or:

```bash
rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-tvos aarch64-apple-tvos-sim
```

Open `apps/apple/FluxTV.xcodeproj` and run the **FluxTV iOS** or **FluxTV tvOS** scheme. The "Build Rust
core" phase compiles `crates/fluxtv-ffi` for the selected platform (optimized even in Debug, because guide
imports are heavy) and refreshes the Swift bindings in `FluxTV/Core/FFI` when the Rust API changes.
Signing is automatic with team `3L5769JKCM`; both apps use the bundle identifier `com.soundtrackgeek.fluxtv`
(one App Store Connect record with iOS and tvOS platforms, which also lets iCloud Keychain share accounts).

Build and test from the command line:

```bash
cd apps/apple
xcodebuild -project FluxTV.xcodeproj -scheme "FluxTV iOS" -destination 'platform=iOS Simulator,name=iPhone 17 Pro' test
xcodebuild -project FluxTV.xcodeproj -scheme "FluxTV tvOS" -destination 'generic/platform=tvOS Simulator' build
```

Debug builds accept launch environment variables for simulator testing (ignored in release builds):
`FLUXTV_SEED_SERVER`, `FLUXTV_SEED_USERNAME` and `FLUXTV_SEED_PASSWORD` add an Xtream account on a fresh
install, and `FLUXTV_DEBUG_AUTOPLAY=<search>` starts the best live match (handy on Apple TV simulators).
`FLUXTV_DEBUG_TAB=guide` opens the guide directly (also accepts `live`, `movies`, `search`, `settings`, or `home` and `countries` on tvOS).
With `simctl`, prefix them with `SIMCTL_CHILD_`.

App icons are generated from the logo geometry:

```bash
swift apps/apple/scripts/make-icons.swift apps/apple/FluxTV/Resources/Assets.xcassets
```

### TestFlight

Builds go to TestFlight automatically through **GitHub Actions** (`.github/workflows/testflight.yml`).
Pushing a version or build bump in `apps/apple/FluxTV.xcodeproj/project.pbxproj` to `master` archives
and uploads both **FluxTV iOS** and **FluxTV tvOS** to App Store Connect using `apps/apple/ExportOptions.plist`
and the repository's `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `ASC_PRIVATE_KEY_BASE64` secrets. You can also
trigger the workflow manually via `workflow_dispatch` for `both`, `ios`, or `tvos`. The apps declare
`ITSAppUsesNonExemptEncryption = NO`, so builds don't wait for an export compliance answer.
`apps/apple/ci_scripts/ci_post_clone.sh` is also kept for Xcode Cloud builds.

To upload from a Mac instead, archive and export with automatic signing. App Store Connect rejects builds
from outdated Xcode betas, so point `DEVELOPER_DIR` at a release Xcode, and bump `CURRENT_PROJECT_VERSION`
first (each upload needs a new build number):

```bash
cd apps/apple
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodebuild -project FluxTV.xcodeproj -scheme "FluxTV iOS" -destination 'generic/platform=iOS' \
  -archivePath build/FluxTV-iOS.xcarchive -allowProvisioningUpdates archive
xcodebuild -exportArchive -archivePath build/FluxTV-iOS.xcarchive -exportPath build/export-ios \
  -exportOptionsPlist ExportOptions.plist -allowProvisioningUpdates
```

`ExportOptions.plist` uses `method = app-store-connect` and `destination = upload`. For Apple TV, automatic
signing needs a registered Apple TV to make a development profile, so archive unsigned and let the export
apply distribution signing (no devices needed):

```bash
xcodebuild -project FluxTV.xcodeproj -scheme "FluxTV tvOS" -destination 'generic/platform=tvOS' \
  -archivePath build/FluxTV-tvOS.xcarchive CODE_SIGNING_ALLOWED=NO archive
xcodebuild -exportArchive -archivePath build/FluxTV-tvOS.xcarchive -exportPath build/export-tvos \
  -exportOptionsPlist ExportOptions.plist -allowProvisioningUpdates
```

The App Store Connect record is **FluxTV Player** (the name "FluxTV" was taken); on the home screen the
app is still called FluxTV.

## Development

Run the Windows guide calculation tests with `cd apps/windows && pnpm test:guide` (Node 22.12+).
Guide UI checks and platform coverage are recorded in [guide validation](docs/guide-validation.md).

Run the Rust unit tests (core parsers, store, HLS segmenter; FFI media server):

```bash
cargo test -p fluxtv-core -p fluxtv-ffi
```

On Windows, prepare the runtime and frontend first (`cd apps/windows`, `pnpm setup:mpv`, `pnpm build`), then run
`cargo test -p fluxtv-windows` from the repository root. This includes an isolated native Credential
Manager test with synthetic credentials; it checks saving, reopening, editing and deleting a source.
The shared core tests also cover legacy migration, database scrubbing and vault failure recovery.
Windows proxy tests cover movie byte ranges and cancellation while awaiting upstream headers.

Playback attempts log `time to first frame` in milliseconds, starting from the channel selection
or retry. On Apple, filter Console/Xcode logs by subsystem `com.soundtrackgeek.fluxtv`, category
`Playback`; the signal is AVKit's display readiness. In Windows development builds, open the WebView
console with `F12`; the signal is libmpv's first `playback-restart`, a playback-start proxy.
Logs contain timing and platform only. Measurements and test coverage are recorded in
[channel startup validation](docs/channel-startup-validation.md).

Smoke-test the core against a real Xtream provider. Put credentials in a `.env` file at the repository root
(it is git-ignored):

```
iptv_username=...
iptv_password=...
iptv_server=http://provider.example:8080
```

```bash
cargo run -p fluxtv-core --example probe --release
```

It adds the source to a temporary database, refreshes the catalog and guide, and prints timings, search
results and now-playing info.

`live_check` does the same through the Apple engine, then starts a channel (or a movie) on the local media
server and prints its URL, which you can open in QuickTime Player or Safari on the Mac:

```bash
cargo run -p fluxtv-ffi --example live_check --release -- "nrk1 hd" 120
cargo run -p fluxtv-ffi --example live_check --release -- "id:movie:19" 120
```

## Roadmap

- Matroska (MKV) movies on Apple devices (remux to fragmented MP4 HLS in the core)
- Series (Xtream `get_series_info`) and catch-up / timeshift playback
- Multiple guide sources per provider

## License

MIT
