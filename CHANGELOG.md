# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/).

## [0.8.4] - 2026-12-31

### Fixed

- Keep channel flipping working on Apple TV when you flip on from a channel that is still loading. FluxTV now
  finishes each flip as soon as the channel is opened.
- Say within seconds that the provider is not sending a channel, instead of trying other ways to play it first.

## [0.8.3] - 2026-12-31

### Fixed

- Keep channel flipping working on Apple TV after a channel that could not be played. Errors now use a system
  alert with Next Channel, Previous Channel, Try Again and Close, which returns the remote to the player.

## [0.8.2] - 2026-12-31

### Fixed

- Show the channel logo, name and programme again when flipping channels on Apple TV. 0.8.1 showed a black screen.

## [0.8.1] - 2026-12-31

### Fixed

- Stop replacing a live channel that plays normally after 15 seconds on Apple TV, iPhone and iPad. A first
  picture that went unnoticed made FluxTV switch to its local relay.
- Stop the local relay from buffering after about 12 seconds. When a provider opens with a burst of video,
  the relay no longer drops segments the player has not fetched yet.
- Show the channel name and programme in the middle of the screen when flipping channels on Apple TV, not
  cut off in the corner.

## [0.8.0] - 2026-12-30

### Added

- Home tab on Apple TV: movies to continue, what is on now in your favorites, and recently watched channels.
- Flip through live channels with the remote on Apple TV, using the system player's channel skipping.
- "Last Channel" in the Apple TV transport bar.
- Movies continue where you left off on Apple TV, iPhone and iPad, with progress on the poster.
  Press and hold a poster to play from the beginning.

### Changed

- The Channels tab in the Apple TV player shows what is on now and marks the current channel.

## [0.7.2] - 2026-12-30

### Fixed

- Keep the cached TV guide when the provider returns an empty guide or an error page, and try again
  at the next refresh instead of 12 hours later.
- Update live channels when the provider returns no movies or series (the cached ones are kept), and
  update the guide even when the channel refresh fails.
- Open the Apple guide at the current time. A day or time you picked is kept for ten minutes after leaving it.
- Refresh an account on Apple devices that was selected while another account was refreshing.
- Try channel logos and posters again after five minutes when a network problem stopped them from loading.
- Show movie titles below the posters on Apple TV.
- Outline the focused programme in the Apple TV guide.

## [0.7.1] - 2026-12-30

### Fixed

- Reopen live channels on Apple TV, iPhone and iPad when the picture freezes, the stream ends or
  AVPlayer reports an error. FluxTV retries up to five times with increasing pauses before showing an error.
- Reopen the provider's HLS after an interruption instead of switching to the MPEG-TS relay, and
  don't move a whole account to the relay when its HLS has already played in this session.
- Reopen the live channel at the live edge when returning to FluxTV on Apple TV. The provider
  connection is closed while the app is in the background.
- Start channels and show lists without waiting for a running guide or catalog import.
- Keep all frames when relaying live MPEG-TS with open GOPs. Reordered frames were mistaken for a
  timestamp reset, which dropped most of the video.

## [0.7.0] - 2026-12-30

### Added

- Countries page on Apple TV, iPhone, iPad and Windows. Search for a country, mark it as a favorite,
  and open it to see all its live TV and movie categories. The shared core works out the country from
  category titles, using names (`SWEDEN HD & HEVC`), prefixes (`UK| SPORTS`) and, for prefixes that
  aren't ISO codes, the other categories with the same prefix (`IS| ISRAEL HD` explains `IS| YES BOXES`).

## [0.6.5] - 2026-11-22

### Fixed

- Play Xtream live channels on iOS and tvOS from the provider's own HLS playlist first, the way
  VektorTV does. Some providers serve HLS even when they advertise only `ts`, and refused the
  app's direct MPEG-TS connection on iPhone with HTTP 403 while accepting AVPlayer's HLS requests.
  If the provider's HLS fails or shows no picture within 15 seconds, FluxTV switches to the local
  MPEG-TS relay. After that, it uses the relay for that account for the rest of the session.

## [0.6.4] - 2026-11-22

### Fixed

- End Apple live startup promptly when the provider rejects the request with HTTP 401 or 403.
  When the account reports that all streams are in use, explain what to close before retrying.
- Keep obsolete Apple live sessions from taking the upstream connection during a channel switch.

## [0.6.3] - 2026-11-22

### Fixed

- Restore AVPlayer's automatic buffering for live channels on iOS and tvOS and wait for a full
  local HLS startup window to prevent playback from stalling just after the first frame.

## [0.6.2] - 2026-11-22

### Fixed

- Keep the last successful catalog when Xtream or M3U returns an empty list or drops a
  previously populated content type. Reject malformed Xtream stream responses and preserve
  the cached catalog's freshness and discovered guide URL on rejected refreshes.
- Restore Windows native setup using checksum-pinned LGPL libmpv archives for x64 and ARM64.

## [0.6.1] - 2026-11-22

### Added

- GitHub Actions TestFlight workflow (`.github/workflows/testflight.yml`) that archives and uploads
  both iOS and tvOS builds to App Store Connect on `master` pushes that update
  `apps/apple/FluxTV.xcodeproj/project.pbxproj`, plus manual `workflow_dispatch` support.

### Changed

- Workspace, Windows app and Apple app version 0.6.1 (Apple build 2).

### Fixed

- Set the macOS `SDKROOT` when building `uniffi-bindgen` inside Xcode's `Build Rust core` phase so
  host C dependencies compile cleanly on CI archive runners.

## [0.6.0] - 2026-10-10

### Added

- Day picker, previous/next day, Now and jump-to-time controls on Windows, iPhone, iPad and Apple TV.
- Sports, news and film category colors, a legend, and accessible programme/category labels.
- Windows arrow-key navigation through channels/programmes, with Enter opening programme details.
- Visible-row guide error states and retry controls, timeline regression tests, and a guide validation report.
- Debug-only Apple `FLUXTV_DEBUG_TAB` launch option for repeatable guide validation.

### Changed

- Guide queries cover the visible time range plus a half-hour buffer on each side; scrolling extends
  the timeline in six-hour steps instead of stopping at a fixed daily window.
- Apple guide uses lazy rows and row-local programme loading, removes the 250-channel limit, and
  keeps channel labels/time headings visible with native tvOS focus sections.
- Workspace, Windows app and Apple app version 0.6.0.

### Fixed

- Discard late guide responses after a provider, channel selection or time-range change.
- Preserve the visible time when extending the timeline backwards and the chosen day when jumping to midnight.

## [0.5.0] - 2026-10-10

### Added

- Time-to-first-frame diagnostics on Apple and Windows, with a channel startup validation report.
- Regression coverage for short startup segments, the transition to normal segments, audio-only
  streams, long keyframe intervals, reconnects, and serving a playlist with just two segments.

### Changed

- Apple live playback opens after two keyframe-aligned startup segments, then returns to normal
  segment lengths. AVPlayer uses a one-second forward buffer and starts without its automatic wait.
- Windows live playback uses a shorter initial cache wait and stream analysis budget; normal
  rebuffering resumes after playback starts, and reconnects use normal analysis.
- Workspace, Windows app and Apple app version 0.5.0.

### Fixed

- Prepare local live HLS playlists before AVPlayer opens them, avoiding an unresolved player item
  when the first playlist response is delayed by longer keyframe intervals.

## [0.4.3] - 2026-10-10

### Added

- Native Windows 11 player validation report covering codec decoding, controls, outage recovery
  and bundled resources; completed the Windows built-in codec playback improvement.

### Fixed

- Reveal the native mini-player above guide and settings pages by clipping the page's painting
  to exclude the measured video rectangle, including layout and window size changes.

## [0.4.2] - 2026-10-10

### Fixed

- Keep plain-text subtitles inside the embedded video area and scale them with the video,
  so browsing panels cannot hide them outside fullscreen.
- Run runtime setup explicitly in the Tauri package script, including pnpm configurations that
  disable automatic pre/post hooks.

## [0.4.1] - 2026-10-10

### Fixed

- Keep the initial loading indicator visible until playback starts.
- Hide opaque browsing panels while native video is fullscreen.
- Cancel a pending upstream request before waiting for its connection lock, so channel switching
  remains responsive when a provider never sends headers; covered by a real HTTP regression test.
- Restrict libmpv IPC to the operations FluxTV uses, excluding the upstream wrapper's unsafe
  synchronous node getter. Player state uses observed-property events.
- Verify bundled license notices along with DLLs when reusing the player runtime.

## [0.4.0] - 2026-10-10

### Added

- Embedded libmpv Windows player with bundled LGPL AC-3, E-AC-3 and DTS audio decoding,
  MPEG-2/H.264/HEVC video, MKV/MP4/MPEG-TS playback and automatic hardware decoding.
- Audio and subtitle track selectors and a movie seek bar in the built-in player.
- Pinned runtime setup with SHA-256 verification, architecture selection, development DLL copying,
  installer resources and third-party notices.

### Changed

- Replaced mpegts.js and WebView2 media decoding with native playback behind the React controls.
  Kept fullscreen, shortcuts, volume/mute persistence, channel zapping and external-player fallback.
- Serialized native lifecycle operations to protect rapid channel changes and React StrictMode cleanup;
  live failures and stalls reconnect with bounded retries.
- Workspace and Windows app version 0.4.0.

### Fixed

- Windows built-in playback no longer depends on optional Windows Dolby audio decoders.
- Cancel pending upstream connections on stop/switch and serialize connection establishment.
  Regression tests cover cancellation before headers and forwarding movie range responses.

## [0.3.0] - 2026-10-10

### Added

- Windows Credential Manager storage for Xtream passwords, M3U playlist URLs and explicit or
  playlist-discovered XMLTV URLs, using the native Windows backend of `keyring`.
- Automatic migration of existing source secrets, with verified writes before removing plaintext
  from SQLite and scrubbing free pages and the WAL. Failed saves retain the previous credentials;
  credential deletion is retried after a temporary vault failure.
- Tests for secure source lifecycle, migration and failure recovery, plus a native Windows
  Credential Manager integration test using synthetic credentials.

### Changed

- Windows settings IPC accepts only the external player setting, preventing access to guide credentials.
- Windows onboarding describes Credential Manager protection. Workspace, core and Windows app version 0.3.0.

## [0.2.0] - 2026-09-30

### Added

- Apple apps (`apps/apple`): SwiftUI app for iPhone, iPad and Apple TV, distributed through TestFlight
  (team `3L5769JKCM`, bundle `com.soundtrackgeek.fluxtv` for both platforms).
  - Accounts stored in the Keychain as iCloud Keychain items, so an account added on iPhone appears on
    Apple TV; passwords never reach the database.
  - Live TV, movies, favorites, recently watched, search, TV guide grid and programme details.
  - AVPlayer playback with Picture in Picture and background audio on iPhone, a portrait channel
    switcher, and the native Apple TV player with a Channels info tab and channel/favorite actions.
  - Generated iOS icon and tvOS layered icons / top shelf images (`scripts/make-icons.swift`).
  - Xcode Cloud support (`ci_scripts/ci_post_clone.sh` installs Rust) and export options for uploads.
  - First TestFlight builds (0.2.0 build 1, iOS and tvOS) uploaded to the "FluxTV Player" record.
- `crates/fluxtv-ffi`: UniFFI bindings (`FluxEngine`) and a local media server for AVPlayer:
  - Live MPEG-TS repackaged into keyframe-aligned HLS (no transcoding), with automatic reconnects and
    idle release of the upstream connection while paused.
  - Movies sniffed by content: MP4 passed through with byte ranges, MPEG-TS served as seekable HLS VOD,
    Matroska reported as unsupported. Provider redirects are reused to avoid HTTP 429 rate limits.
  - One upstream connection at a time, so single-connection accounts can zap.
- Core: `hls` module (TS segmenter, DVB AC-3/E-AC-3 relabelling, live and VOD playlists, TS probing),
  runtime (in-memory) source passwords, and favorite backup/restore.

### Changed

- Workspace, core and Windows app version 0.2.0.

## [0.1.0] - 2026-09-30

### Added

- Shared Rust core (`crates/fluxtv-core`):
  - M3U / M3U Plus playlist parser (attributes, `#EXTGRP`, `url-tvg` header, content kind detection).
  - Streaming XMLTV parser with gzip support and timezone-aware timestamps.
  - Xtream Codes API client with lenient JSON handling, account info, live and VOD catalogs.
  - Detection of pasted Xtream `get.php` links (including the `password=…=m3u_plus` typo).
  - SQLite store for sources, categories, channels, EPG, favorites, watch history and settings.
  - Ranked channel search with Unicode normalization (superscript quality tags, accents, Nordic letters).
  - EPG matching by channel name for channels without an EPG id.
  - `FluxCore` façade with background-friendly catalog and guide refresh and progress reporting.
  - `probe` example for end-to-end testing against a real provider.
- Windows app (`apps/windows`, Tauri 2 + React + TypeScript):
  - Provider onboarding and management (Xtream and M3U), account status display.
  - Live TV and Movies browsing with filterable categories and virtualized lists for 50k+ channels.
  - Global search, favorites, recently watched.
  - Now/next info, programme details, "up next" list and a 24-hour TV guide grid.
  - Built-in MPEG-TS player (mpegts.js) with reconnect, stall recovery, fullscreen, zapping and shortcuts.
  - Native playback with seeking for movies.
  - Local stream proxy that hides credentials and enforces a single upstream connection.
  - External player support (mpv / VLC auto-detection or custom path).
