# 4.2.4

- Give each bottom bar exactly one glass owner. The native iPad glass layer wins the tab bar and mini-player; the window-pass fallback checks for it before mounting, drops its own plate when the native one appears, and skips its backing undo in that case so it cannot paint over the native material. The iPhone mini-bar capsule is switched off on iPad (round artwork unaffected). Overlapping capsules were what made the tab bar look like a plastic remake of Liquid Glass.
- Make the shared material read as glass: the specular sheen is a narrow top-edge highlight instead of a full-height white wash, its alpha is capped regardless of boost, and the neutral tint has a hard ceiling.
- Put glass in the player on iPad: a rounded card behind the whole control block (title, progress, time, transport, tools) and a circle behind every key (shuffle, previous, play, next, repeat, share, queue, lyrics and the two top keys). Plates sit behind the controls, never resize them and never change a hit region; nested controls are skipped so a key cannot get a second rim.
- Activate a player hook on the transport row and make the window scan breadth-first: the previous depth-first walk exhausted its node budget in the Home feed and never reached the modal player, which is why the player never mounted.
- Report the player and the key count in Studio's **Glass status**, and label the two bars as native glass.

# 4.2.3

- Put glass on the player's transport keys: each of the previous, play and next buttons now carries its own decorative glass circle, inserted behind the button so the glyph is never blurred and the button keeps its hit region.
- Mount the transport row again: the iPad player wraps each key in its own view, so the pass now takes their **common ancestor** (tightest match wins) instead of requiring one shared superview — that requirement is why the row never mounted on a real device.
- Recognise the mini-player by shape as well as name: Spotify's bar identifier, any bar-shaped `NowPlayingBar` / `MiniPlayer` / `MiniBar`, then the compact bar around the play key, all height-bounded so a page-sized view cannot win.
- Rescue a failed lyrics source instead of reporting "no lyrics found": every single-source failure now tries LRCLIB (free, token-less, time-synced) and then Genius when its switch is on, and the provider line names the source that actually answered. The Apple Music TTML experiment still asks nothing else.
- Start the auto-select chain with LRCLIB. The chain has a fixed budget and the key-gated providers used to spend all of it before LRCLIB (ninth) was reached; word-level sources are still consulted inside the upgrade window.
- Resolve LRCLIB titles that carry suffixes: try the title, the suffix-stripped title and the bracketed-base title, then fall back to a scored search gated on title and duration with artist as a tie-break.
- Stop the Musixmatch path from crashing on an empty subtitle list (`subtitles.last!`) and treat an all-interlude result as "no lyrics" so the safety net can continue.
- Report `Player buttons: N of 3 glass` in Studio's Glass status.

# 4.2.2

- Clear Spotify's own opaque bar backing (background colour, bar material, `TabBarGradientView` / `TabBarBackgroundView`) with a captured undo for every change, so the plate is real see-through Liquid Glass over the page instead of a lighter capsule painted on a black pill.
- Stop honouring the stale `ShrubifyNativeTabletGlass` key inside the chrome pass: a value written while the feature did nothing could silence the whole surface. Only the master switch and Reduce Transparency decide now; Increase Contrast still strengthens the rim.
- Report on the Studio page which surfaces the current Spotify build exposes (`Glass status`), so a missing surface is visible instead of guessed at.
- Anchor on the real tab items and transport buttons, never on a single container class name.

# 4.2.1

- Make the chrome glass visible instead of theoretical: plates were mounted at subview index 0, i.e. *under* Spotify's opaque pill, and the shared material's neutral tint (about 7% white) disappears on near-black chrome. Plates now insert above a detected opaque backing and carry a boosted tint, sheen and rim that still scale with the Studio intensity setting.
- Anchor on the real controls rather than on classes: the union of the `TabBar.Item.*` views (falling back to `tabs-container-view-identifier` / `TabBarView`) shapes the tab capsule, and the union of the previous/play/next buttons shapes the transport row. Those accessibility identifiers survive Spotify redesigns, so the material no longer depends on one renamed class.

# 4.2.0

- Put Liquid Glass on the surfaces that were still flat on iPad: the tab bar, the mini-player and the player's transport controls each get one decorative plate from a single shared material, so the expanded player itself now carries glass instead of only the two bottom bars.
- Find those hosts from the window that is already laying out, by accessibility identifier (`tabs-container-view-identifier`, `SPTNowPlayingBar`) and class name (`TabBarView`, `PlaybackControlsElementsUnit`), so a renamed Spotify class cannot silently drop the material again. The pass is bounded (fixed depth, node cap, one scan per 0.5s) and idempotent.
- Ship the iPad bottom-bar glass on by default, keep one material per surface (the bar backing and the chrome pass recognise each other's plates), and honour the master switch, the iPad bar switch, Increase Contrast and Reduce Transparency.

# 4.1.9

- Rebuild Liquid Glass as one shared material for the player, tab bar, mini-player, lyrics key and the native iPad bottom bars. iOS 26 uses `UIGlassEffect`; older supported versions use a tuned blur with the same rim and specular sheen, and Reduce Transparency still yields an opaque fill.
- Add a single Studio -> App appearance -> Liquid Glass page with a master switch, Clear/Regular/Tinted material, live intensity and the iPad bottom-bar backing, so the same choice applies on iPhone and iPad.
- Default the native iPad bottom-bar glass on and drive it from the same master switch.
- Restore the custom lyrics entry in the native player: it joins the recognised footer row on iPhone and falls back to a floating Liquid Glass button on iPad layouts without that row.
- Harden in-stream ad blocking with ad-break endpoint matching (`adbreak`, `adslot`, `UpdateAdState`, `SetAlwaysEligibleForAdBreak`, `adlogic`, ad media paths) and independent kills for the ad-slot registrar, ad state controller and Betamax audio-ad picture-in-picture service.

# 4.1.8

- Repair native hit regions for lyrics Close and timing controls; preserve the already working controls.
- Scope dismissal to its modal, add escape routes and isolate fullscreen input.
- Remove per-item iPad glass and its scrolling and window-discovery hooks. Keep native covers and controls; allow a single optional backing per supported bottom bar.
- Require actual iPad UI interaction tests on production components before publishing.

# 4.1.7

- Replace black lyrics containers with a continuous, hue-preserving blurred artwork backdrop and tested contrast limits.
- Add live earlier/later/reset timing controls and preserve the offset in lyric seeking.
- Improve real word-fill visibility and sampling, respect Reduce Motion, and distinguish word- versus line-synced sources.
- Fix square glass controls, add compact floating materials and support the wider native iPad dock without changing native interactions.

# 4.1.6

- Match the native player footer with a compact white custom-lyrics icon.
- Bring back blurred artwork with a rounded high-contrast reading panel and constrain lyric rows to the actual panel width.
- Add iOS 26 glass to custom-lyrics controls and decorative glass to compatible native iPad tabs/mini-player without replacing controls or changing layout.
- Respect accessibility settings and keep a static album-art fallback when animation or Metal is unavailable.

# 4.1.5

- Improve original custom lyrics contrast over all covers, keep inactive lines sharp, and add a clearly styled lyrics button.
- Restore local Shrubify plan labels across endpoint versions while preserving subscription and billing details.
- Isolate optional ad hooks, retry lazy class registration safely, enable the guarded audio-ad getter, and retain filtering with native lyrics.
- Preserve working native iPad UI; defer Liquid Glass redesign.

# 4.1.4

- Restore the original Shrubify fullscreen custom lyrics renderer, word animations, scrolling, credits and Metal background removed by the Evolved port.
- Reconnect saved appearance settings, ShrubPanel/settings entry points and a footer button with its own layout space.
- Adapt expanded providers to the original renderer without inventing word timing; preserve syllable boundaries, RTL/CJK text and contributor links.
- Restore guarded real-player capture and direct-clock support, clear stale playback state on track changes, and keep native iPad UI recovery intact.

# 4.1.3

- Restore native iPad player/presentation and skip custom tablet UI hooks that covered fullscreen and playback controls.
- Restore native tablet navigation, mini-player and entity-page layouts; avoid injected capsules, native-bar clipping and conflicting remote flag overrides.
- Retain metadata crash guards, startup recovery, expanded lyrics providers and stored preferences. Explain iPad recovery in settings.
- Remove the misleading standalone capsule check from release acceptance; retain native compilation and behavioral regressions.

# 4.1.2

- Fix the playback crash confirmed from the released 4.1.1 binary: current Spotify does not support the legacy `artistTitle` getter called by the new player and Replay. Read display metadata through an exception- and ABI-checked bridge.
- Add recovery after an incomplete startup so optional UI hooks can be disabled on the next launch without clearing app data.
- Bound navigation hosts by tab count, stop inflating their frames from tablet-wide measurements, clear the actual legacy blur material and restore clipping on disable.
- Add modern/legacy/throwing metadata regressions, startup recovery tests and an iPad simulator rendering check using the production navigation surface code.

# 4.1.1

- Repair responsive player geometry, mini-player sizing, redundant tab backing and adaptive glass materials.
- Fix unsafe lyrics/Siri parsing, lyrics cancellation/deadlines, endpoint changes, token clearing and translation cache invalidation.
- Correct SponsorBlock disable/seek/action handling, Replay identity/counting, sleep-timer confirmation and scene-aware panel presentation.
- Add player geometry, cancellation, pause ABI and long-podcast regressions; align current version labels and documentation on 4.1.1.

# 4.1.0

- Replace the old glass renderer and Taurus/Vitrine material integrations with Evolved’s player, tab bar, mini-player and home/library/album/playlist/artist UI.
- Add the complete twelve-provider lyrics layer, Auto Select/source ordering, word timing, translation, romanization and typography controls.
- Preserve Shrubify branding, Replay, ShrubPanel, ShrubQueue and the sleep timer; Studio now opens the Evolved controls.
- Fix settings/popup navigation, player capture with native lyrics, lyrics activation/disable handling, bounded provider requests, stale results, cache identity and log redaction.
- Align the app, source feed, README, release notes and packaging on 4.1.0. In-app version labels derive from `control`.
- Require iOS 17.4 or later; system glass effects require iOS 26 or later. Device testing remains unverified.

# Local patch on beta/4.2.5 — restore Premium patching

- Restore the opt-in "Overwrite configuration" switch. The bundled Premium
  snapshot is applied only when the user asks for it, so the 4.x live-config
  crash fix remains the default.
- Persist the patched `customize` response again, bound to the Spotify build
  and cache-schema version instead of the bearer token. Spotify rotates access
  tokens between launches, so token binding discarded the cache and let warm
  relaunches fall back to Free. Upgrading clears old cache state and the
  remote-config cache to force one fresh patched response.
- Stop replaying cached Premium data when premium patching is disabled, and
  drop the cache when patching/overwrite settings change.
- With overwrite enabled, resume the 3.0.6 synthetic account-validation reply
  so the backend cannot downgrade the spoofed entitlement.
- Patch the transport Spotify 9.2.x actually uses. The RPC delegate moved from
  `SPTDataLoaderService` to `SPTCoreURLSessionDataDelegate`, so no bootstrap,
  customize or browse feed reached the patcher: the account stayed on the Free
  plan and home-feed ads came back. 9.2 now activates premium patching groups
  up front instead of waiting for a bootstrap response the old delegate never
  delivers, and one task is owned by exactly one transport hook so a body can
  never be buffered or delivered twice.
- Patch the endpoint 9.2 actually uses for product state:
  `nebula/v1/configuration/attributes`. The old bootstrap/customize bodies are
  gone on 9.2, and the attributes request is conditional, so every launch after
  the first answered 304 with no body and the core reloaded Free state from its
  cache. The request hook drops the cache validators so a real
  `AccountAttributesResponse` arrives, and the response is rewritten to Premium
  before the core ingests it. The 9.2 remote configuration
  (`remote-config-resolver/v3/configuration`) gets the same body fix and its
  ad/upsell assignments are neutralised.
- Expose Spotify 9.2's manual Playlist Mixing ("Zephyr" / DJ-style mixes): a
  new Mixing section in Shrubify flags forces the playlist Mix button, "create
  mixed playlist", transition editor, reorder/reorder-on-Auto-Mix, transition
  presets, undo/redo and related remote-config flags that ship disabled. The
  `mixing-tools` attribute is asserted through the patched account attributes.
- Update release and policy regressions for the restored opt-in behaviour.

# 4.0.0

- Replace blocking lyric interception with an asynchronous, deduplicated loader. Bound the provider chain, cancel superseded network tasks and prevent old provider/fallback results from restoring invalidated lyrics.
- Deliver one completion per intercepted request, isolate replay state by task identity, and release partial buffers on errors/cancellation. Preserve live account configuration and allow signup, reconnect and configuration requests beyond the old 30-second cutoff.
- Isolate Shrubify settings in an independent UIKit window. This removes Spotify navigation ancestry from settings; device confirmation of the reported TabNodeDataProvider assertion remains required.
- Keep custom lyrics open while fallbacks load. Add loading/retry and Follow lyrics controls; preserve pause/play, elapsed/remaining time and progress scrubbing. Reconcile rejected/clamped seeks promptly and keep pause updates independent of seek state.
- Safely parse provider timestamps, retain the final lyric line, recognize instrumental success, and allow timed fallbacks when the main provider is plain text.
- Bundle the Metal shader correctly for IPA installations, reuse unchanged artwork textures, refresh artwork on track changes, and respect app activity, Reduce Motion and Low Power Mode.
- Resolve presentation windows dynamically, use ARC-correct private icon initialization, and avoid duplicate tab control actions.
- Correct Studio preset labeling after edits. Improve Replay repeat recognition and track identity while preserving legacy records.
- Add compiled regression coverage for cancellation, request isolation, parser edge cases, fallback invalidation, deduplication and seek reconciliation. These checks do not replace device compatibility or energy measurements.

# 4.0.0 beta 4

Replace hosted-scene-dependent lyric updates with visible-only live player state sampling. Register the modern playerStateDidChange: callback; use Spotify’s isPaused and positionAsOfTimestamp state fields; synchronize seeks, highlight and controls through one clock. Add pause/play and a scrubbable progress bar with elapsed/remaining time. Sort line timestamps together with layouts, guard row counts across track changes, and protect native playback/observer calls at the Objective-C boundary.

Shrubify Settings now uses a plain UIViewController inside its independent UIKit sheet instead of claiming to be a registered Spotify page. This further isolates the page-registry failure path in the prior crash report. No new crash report was provided for the latest recurrence, so its cause remains unconfirmed.

# 4.0.0 beta 3

Move Shrubify Settings into a standard UIKit navigation sheet and supply a nonempty settings URI. This targets the supplied Spotify 9.1.94 crash report: a button action raises from the TabNodeDataProvider.swift:49 missing-page path. The matching SpotifyShared UUID was verified before examining the caller. No global exception suppression or bundle-ID change is used. Device confirmation remains required.

# 4.0.0 beta 2

Fix lyric seek clock/scroll synchronization and stale-position callbacks; reserve space for the lyric header; remove nested ShrubPanel navigation when opened from Settings; add ordered missing/error lyric-provider fallbacks; add an optional Taurus-inspired prominent glass treatment above Vitrine. Guard non-finite playback positions, missing native lyrics indices, romanization failure and out-of-range lyric timestamps. Pause/dismantle Metal backgrounds and lower their rate in Low Power Mode.

The supplied Taurus and Vitrine archives share the underlying system material. This is a distinct prominent surface preset, not a full Taurus port. Crash reports and device testing remain necessary; this release cannot certify no crashes, heat or battery drain.

# 4.0.0 beta 1

Search and export Replay history; search snapshots; adjust custom lyric timing; save artwork radius in Studio layouts; customize ShrubPanel shortcuts; improve settings text/metrics layout; reduce repeated summary and notification work. Existing player and glass integration remain unchanged. See V4-BETA.md for limits, migration and validation.

# 3.0.6

- Tap custom lyric lines to seek using Spotify’s seconds-based seek API; unsupported builds show a message.
- Optional custom-lyrics-only setting hides the native lyrics card/preview after restart, without changing the saved player layout.
- Replay shows retained play/artist counts and seven-day listening time.
- Fix paused-time overcounting in Replay by preserving cleared sample timestamps.

Validation: source checks only locally; native compilation, actual IPA build and device testing remain required. This setting hides native card/preview entry points; it does not uninstall Spotify’s lyrics implementation or intercept every possible deep link.

# 3.0.5 (release candidate)

Repair Orion/Swift support caching, simplify glass rendering, improve settings text layout, and fix Studio navigation and saved-layout button behavior. See RELEASE-3.0.5.md for validation status.

## Shrubify 3.0.3 — Identity and incremental-build patch

- Fixed visible **Eevee** subscription and Premium badge labels; the app now shows Shrubify in those positions.
- Replaced the hardcoded 2.0.0 in-app version with a build-time version generated from `control`.
- Added preflight branding/version checks to prevent these exact regressions.
- Cache the compiled tweak package **and** custom injector by source/toolchain hash; when only the compatible base IPA changes, re-inject without rebuilding the same tweak. The first build after source changes still compiles normally.
- Reduced `cyan` IPA ZIP compression from level 9 to level 3. This reduces compression work at the cost of a potentially larger IPA; ZIP format and injection validation are unchanged.
- Reduced Homebrew tool installation when cached compiled components are restored.
- Replaced stale upstream-facing troubleshooting and contribution docs with Shrubify-specific instructions. Kept upstream license, credits and original README under `README-UPSTREAM.md`.
- No new experimental player hooks, color scheme changes or signing changes.

**Build status:** Sources and workflow are statically checked; a macOS Actions build and actual device tests are still required. Runtime varies with the runner, cache availability, network download, and size of the IPA.

## Shrubify 3.0.2 — iOS 14 compatibility and faster builds

- Fixed four distinct Swift compiler errors confirmed by the 3.0.1 GitHub Actions log: iOS 15-only `.monospacedDigit()`, iOS 16-only `.bold()`, and iOS 16-only `Button.fontWeight()` calls in the new 3.0 views.
- Replaced affected UI modifiers with iOS 14-compatible font styles while retaining Studio, Replay, ShrubPanel and ShrubQueue.
- Moved fast source/preflight tests to the very start of the macOS job, before the IPA download, Xcode selection and dependency installation.
- Added an iOS 14 SwiftUI API regression check and automated fixture tests for the precise patterns that broke the build.
- Cache the precompiled SwiftProtobuf dependency and save it immediately after a successful dependency build; future builds can skip recompiling it even when a later tweak build previously failed.
- The full IPA build still needs a macOS Actions runner, and cache misses or changes to the dependency script/Xcode version will require an initial rebuild.

**Verification:** Swift syntax parsing, shell checks, YAML parse, Python regression tests, and applied-patch testing. No complete iOS compile or device test was available in the current environment.

## Shrubify 3.0.1 — Source reliability update

- Split the complex Studio SwiftUI builder into smaller views to improve compilation and maintainability.
- Simplified the Replay history graph’s sizing and date rendering expressions.
- Stopped the Replay timer and its observers when listening tracking is disabled.
- Added automatic compiler-error summaries to GitHub Actions and a small diagnostics artifact when compilation fails.
- Added regression tests for parsing both ordinary and ANSI-encoded Swift build errors.
- Preserves the Spotify palette, Shrubify identity, and the existing Studio, Panel, Replay, and Queue features.

**Verification:** Swift syntax parsing, YAML parsing, shell/Python checks and automated source-generator/diagnostics tests. This does not substitute for a real macOS compilation and device test.

# Shrubify Changelog

## 3.0.0 — Listening is easy with Shrubify! (source release)

### New
- **Shrubify Studio:** Four music-player presets and adjustable existing player options including artwork corner radius, without changing Spotify's palette.
- **Named Studio layouts:** Save and restore up to 12 sets of player/backdrop/mini-player options.
- **ShrubPanel:** New SwiftUI navigation hub, reachable from Shrubify settings and a mini-player long press when the supported observer attaches.
- **Shrubify Replay:** Opt-in, device-local track and listening-time estimates, top songs, top artists, seven-day trends, playback counts, privacy control, and erase action.
- **ShrubQueue:** Shortcut to the in-app queue where Spotify's navigator is captured; single-song bookmarks and local recent-listening snapshots.
- **Diagnostics setting:** Mini-player long-press shortcut can be turned off to keep the former karaoke interaction.
- **GitHub docs:** Current README, technical setup, testing checklist, issue forms and release notes.

### Performance and resilience
- Replay polls at most once every 10 seconds with a 2-second timer tolerance, rather than adding another high-frequency view hook.
- Replay persistence is throttled and its on-device database is bounded.
- Playback tracking pauses while backgrounded; no time is backfilled for missed samples.
- Presentation of ShrubPanel guards missing windows, duplicate modals and unavailable navigation APIs.
- Public release notes distinguish automated builds from device-verified releases.
- Build workflow runs a fast syntax/shell preflight and invokes the build script through Bash to avoid lost executable-bit failures.

### Compatibility / known issues
- This is a **source update**, not a claim of successful macOS compilation or iPad validation.
- UI hooks remain dependent on Spotify internals. Studio and queue navigation can vary by Spotify version; Replay depends on MediaPlayer now-playing metadata.
- Queue snapshots do not reconstruct Spotify's real queue.
- No guarantee of zero crashes; use Stability Mode to isolate optional hooks and attach logs to bug reports.

## 2.0.0
- Shrubify branding, artwork, developer attribution, diagnostics and Stability Mode.
- Preserved upstream author credits and GPL-3.0 license.
