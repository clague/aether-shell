# Upstream sync plan (caelestia + OP)

Snapshot: 2026-12-26, after fetching `caelestia`, `midnight`, `op`.

- `caelestia/main` is at `6dfba122`; last imported point is upstream `b51fdb35`
  (cherry-picked here as `f2f45b81` and `8dca7e48`), so 74 upstream commits are pending.
- `caelestia/stable` is `v2.6.0` (`e357dfb2`), 32 commits behind `caelestia/main`.
- `midnight/main` is unchanged at `f4ade958` and already merged.
- `op/main` has only docs/packaging after our last imports. Its large feature work is on the
  unmerged `op/sync-upstream-latest` branch (`f00511ba`, 68 commits since `73f46e49`).

Progress: C1 is complete. C2 is complete for all selected low/medium-risk items on
2026-12-26: lock faceAuth/Visage + `enabled`/`hidden` + restore state, GameMode `options` map
(with legacy config migration), video wallpaper auto-pause merged into `WallpaperPauser`, and
video pause/resume easing. Remaining C2 refactors are low-value-only (`5cbf60e7` absolute QML
imports, `80bd0021` fully qualified C++ QML types, `0314f12c` Qt::QmlModels link); C3 is
untouched.

Rules for every step:

1. Never merge or cherry-pick upstream wholesale. Port into the Aether tree one logical change
   at a time; upstream `Caelestia` paths/namespaces map to `Aether`.
2. Keep Aether-owned features (`aether.features`, `aether.variants`, CLI, Doctor, QuickShare,
   Qt theme, screenshot editor, MiDnight/OP imports) unless a step explicitly replaces one.
3. Every step gets its own small commit(s), tests where possible, and a provenance row when a
   file is newly imported or substantially taken from upstream.
4. Run `./tools/verify.sh` before closing a step. Do not batch unrelated upstream areas.

### Pending Caelestia triage — 2026-12-26

Triaged all 74 commits in `b51fdb35..6dfba122` before starting C3:

- Already covered in main (kept, no duplicate port): C1/C2 items and earlier local ports
  (`40bb89f2`, `374d3ce3`, `e2548b68`, `f6fd2ae2`, `e357dfb2`, `a1cceed4`, `ef5f7656`,
  `179c6203`, `72f60b1d`, `cb43fc71`, `0e6da612`, `284d111f`, `6e6577dd`, `fd630ffe`,
  `466aaaf5`, `872554e6`, `e2d12b9c`, `18e5e002`, `9a60cc0b`, `77a7e1e7`, `08a82412`,
  `df1bf2a5`, `7188d480`, `b9a15ba9`, `7007350c`, `019bda23`, `795e4350`, `bcbb5d51`,
  `39fab9b5`, `3605357e`, `1e44367c`).
- Local equivalents already present: `6dfba122` (manual TextMetrics elision and
  `WrapAtWordBoundaryOrAnywhere` in `Notification.qml`), `ebe500dd` (`animate: true` on local
  notification text), `5eed782b` (local areapicker has no `RegionSelectOverlay`),
  `6243d2dd` (no C++ notif models; local `NotifData` already has reactive image updates).
- Ported during triage: `8c92a8cf` default/first action fallback for `actionOnClick`.
- Deferred (not low-risk fixes): `c0451ad8` (needs the lib `media::videoFrame` API / C3),
  `7490f463` (custom notification action hints feature), `36cc254b` (video profile pictures
  feature), plus the C3 batch below.
- Skipped: Nix/CI/packaging commits (`392906cb`, `2d186dd7`, `9e9bc9b9`, `dd7414e2`,
  `886941fe`, `acd4024b`, `b67a32cb`, `d88fc0a1`, `8c3cb1d5`, `2665432b`, `4cb1b36b`,
  `e72df8eb`, `f80a9807`, `3628f561`, `8ba51e4b`) and low-value refactors (`5cbf60e7`,
  `80bd0021`, `0314f12c`).


## Caelestia phases

### C1 — Hyprland 0.57 compatibility (do first)

- `40bb89f2` Hyprland 0.57 workspace addresses/API, adapted to Aether's custom bar,
  area picker, window info, notifications and Hypr helpers.
- `374d3ce3` keep-awake disables idle monitors directly instead of trusting an inhibitor.
- `e2548b68` caps/num lock binds: `transparent` + `submap_universal`.

This is independent of `caelestia-lib` and matches the installed Hyprland 0.57.2.

### C2 — v2.6.0-era fixes and features (before the architecture batch)

Port selectively, keeping custom models where they already exist:

- Lock: `f6fd2ae2` generic face auth + Visage, `e357dfb2` `lock.enabled`/`lock.hidden`,
  `a1cceed4` PAM messages, `ef5f7656`/`179c6203` lock restore state.
- Small fixes: `72f60b1d`, `cb43fc71`, `fb870e26` Bluetooth; `0e6da612` invalid Hypr JSON;
  `284d111f` `LANGUAGE`; `6e6577dd` nmcli proc cleanup; `fd630ffe` dashboard clamp;
  `466aaaf5` battery wrap; `872554e6` sidebar state; `e2d12b9c` utilities lerp;
  `a1a2be81`/`18e5e002` shaders; `9a60cc0b`/`77a7e1e7` image cache.
- Additive/config: `08a82412` OSD settings, `df1bf2a5` screen rounding, `7188d480` visualiser
  center gap, `b9a15ba9` GameMode options map (adopted 2026-12-26: local feature toggles
  stay alongside the map; legacy booleans migrate on load). `7007350c` has a local equivalent
  (`pauseWallpaper` quick toggle).
- Video wallpapers `019bda23`/`795e4350`: merged into the existing `WallpaperPauser` (locked,
  focused fullscreen and existing overlap/battery/manual rules) and main `VideoWallpaper.qml`
  plus C++ `VisualSource` pause/resume easing; no second pause stack.

### C3 — post-v2.6.0 architecture batch (do not mix with C2)

Each is its own decision/branch:

- `caelestia-lib` dependency + CMake macros + Qt 6.10 (`691289d4`, `d80556bc`, `ffd9b9cf`,
  `dd7414e2`): requires packaging the new library for AUR/Nix and keeping our version logic.
- C++ Scheme/Wallpapers (`d7da41fd`, `a16c9a39`, `2db5a09b`, `23152036`): overlaps the heavily
  modified `services/Colours.qml`/`Wallpapers.qml`, tree-wide `Colours.` consumers, CLI scheme
  state, and moves `paths.wallpaperDir`/`services.smartScheme` to lib config.
- Notifications C++ rewrite (`db5a1e57`..`6dfba122`): overlaps Aether/MiDnight notification UI.
- FileDialog rewrite (`039ff5c8`): overlaps modified `components/filedialog` and raises Qt to
  6.10.
- Region picker/annotations (`de243690`, `94e2e4b4`, `5eed782b`): overlaps the existing
  `modules/screenshoteditor` + `modules/areapicker` + CLI screenshot flow.
- Recorder lib state (`8b3ba15e`) and internal IPC registry (`4a11471f`): needs CLI record
  protocol alignment (`record start|stop|toggle-pause`) and QML call-site review.

Skip/adapt separately: upstream CI workflows and removal of
`scripts/qml-lint-conventions.py` (our gate owns that script).

## OP phases

### OP0 — monitor `op/main`

`op/main` has no new feature code for us; it only has README/AUR/installer/doc changes.
Do not import: they conflict with Aether's own packaging and D10 (pattern lock).

### OP1 — triage `op/sync-upstream-latest`

Treat this branch as a feature backlog, not an upstream merge. Start only after C1/C2 so the
Hyprland 0.57 and config base is stable. Order candidates by isolation:

1. Network/security features (native polkit dialog, Wi-Fi/hotspot QR sharing, nmtui-grade
   profile/802.1X/VPN controls): useful, but must be ported on top of Aether's audited Wi-Fi,
   hotspot and credential code; one feature per commit.
2. UI features (GlassRim, dock ripple/edit mode, lock layout editor, overview drawer): high
   visual/feature overlap with Aether's variants and screenshot/lock work; evaluate only after
   C2/C3 decisions.
3. AI/launcher/clipboard/voice: overlaps Aether's AI endpoint/security work and existing
   clipboard; require explicit product decision and security review.
4. Wallpapers/live wallpapers/per-workspace pause: wait for the C3 scheme/wallpaper decision
   and keep a single wallpaper engine.
5. Docs/installer/dist commits: skip; Aether has its own packaging.

Use a separate `sync/op/<date>` branch, `git cherry-pick -x` only for selected commits after
adapting them, and record provenance in `docs/provenance.md`.

## TODO / deferred

- [ ] **UI visual pass — ON HOLD (user asked to shelve on 2026-12-26).** Do not start
  without explicit user confirmation. Candidates from OP: GlassRim (`cc3f32fe`, `95d0091d`,
  `82212d36`), dock edit mode (`5a1a12ac`), lock layout editor (`09e93286`, `2719ee7d`,
  `2f5f4e05`), overview drawer (`a2c2055c`, `bd060897`). Concept previews were rendered to
  `/tmp/opencode/visual-previews/` for review; regenerate them before picking a direction.
- [x] OP advanced network profiles (`d465bc58`, 2026-12-26): profile/802.1X/IP routing,
  NM VPN/WireGuard import, hostname/networking controls and saved-connections view on top
  of the local nmcli backend; local VPN provider and known-good hotspot code retained.
- [x] OP network popout height cap (`55ca725a`); no `create_ap` dependency.
- [x] Notification click activation (`cef22221`): source-window resolution, special-workspace and
  minimized-window restore, tray/desktop fallback.
- [x] Live wallpaper per-workspace pause (`51ee0b8c`, `82e46521`) merged into the existing
  `WallpaperPauser`/video engine instead of adding OP's second wallpaper implementation.
- [x] Clipboard manager (`f32c5306`, `0a709667`, `4a7675a2`, `2f05082d`, `5719f3e5`,
  `be82f34e`): native searchable history/emoji modal, image previews, delete/copy and
  Nexus Services > Clipboard settings. Optional via `aether.variants.clipboard`; default
  `Midnight` keeps the launcher clipboard panel, `Op` selects the standalone window.
- [x] Per-app notification controls (`f2fce464`): block/popup rules in Notifications.
- [x] ~~Voice typing~~ removed on 2026-12-26: the user decided dictation belongs to the input
  method; do not re-import it from OP.
- [x] Applicable dock fixes (`e4d42d55`, `a51d3dc9`, `d7a6bbc7`): closed-dock scale/bottom
  margin alignment and bottom-edge click/hover strip.

Progress (2026-12-26): low-risk OP fixes adopted directly into `main` before the larger
backlog: `5a3d1223` Qt 6.12 HTTP/2 crash workaround + remote cover-art cache + collapsed menu
hitbox fix, `aaa49f67` interface sizes down to 65%, `ce598aed` polkit password focus + IPC,
`31f8ee0a` Hypr trailing refresh coalescing, `f00511ba` overview screencopy detach before
closing windows, `843f2fec` Wi-Fi/hotspot QR sharing in Nexus, `0c01a533` virtual-output
handling in display layouts, `8c87ec6d` launcher `=`/`?` prefixes routed to the local
sidebar AI assistant, `59164d21` lid-close keep-awake mode via logind inhibitor, and the
advanced network/802.1X/VPN/hostname controls. Also adopted `19674efe` monitor hotplug
reconciliation and the applicable `418ca6c7` audio/bar/dock fixes. Multi-monitor workspace
distribution (`1133b3f7` + `418ca6c7` gestures), notification click activation, live wallpaper
per-workspace pause, per-app notification controls and the remaining dock edge/scale fixes
were added on 2026-12-26. Voice typing was removed the same day because dictation belongs to
the input method; the clipboard manager is optional, with the launcher panel as the default
and the native window selectable in Nexus. Remaining OP areas: UI visual pass (on hold),
installer/packaging commits (skipped), and full chat-AI upgrades that were not part of the
approved batch.
