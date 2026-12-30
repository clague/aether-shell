<h1 align=center>Aether</h1>

<p align=center>English | <a href="README.zh-CN.md">简体中文</a></p>

<div align=center>

Aether is a Quickshell desktop shell merging **MiDnight Shell** and **OP-Caelestia** on top of
upstream **Caelestia**. One shell, one config, one CLI — features toggled, not forks juggled.
</div>

<p align=center>
<a href="#installation">Install</a> ·
<a href="hypr/README.md">Hyprland config</a> ·
<a href="docs/README.md">Docs</a> ·
<a href="docs/architecture.md">Architecture</a>
</p>

> [!NOTE]
> This is a merge of three GPL-3.0 projects: [caelestia-dots/shell](https://github.com/caelestia-dots/shell)
> (upstream), [dim-ghub/midnight-shell](https://github.com/dim-ghub/midnight-shell) (the
> baseline), and [OVERxPOWERED/op-caelestia-shell](https://github.com/OVERxPOWERED/op-caelestia-shell).
> See [Credits](#credits) and `docs/provenance.md`.

## The Aether suite

Aether Shell is this repository. Two optional companion projects live in their own repositories:

| project | what it is | how to install / manage |
|---|---|---|
| **Aether Shell** (this repo) | the Quickshell desktop shell, the in-tree `aether` CLI (scheme, wallpaper, screenshots, recording, Hyprland config, Firefox native-messaging hosts, setup and doctor), the Hyprland config in `hypr/`, the Qt platform theme, and the Doctor checks | AUR `aether-shell-git`, or build from source below |
| **[aether-sddm](https://github.com/clague/aether-sddm)** | standalone SDDM login theme that follows Aether's colour scheme, wallpaper and avatar | optional; prefer AUR `aether-sddm-git`, then `aether sddm setup` (manual fallback: `aether sddm install`) |
| **[aetherfox](https://github.com/clague/aetherfox)** | standalone Firefox UI theme (userChrome/userContent and fx-autoconfig) | optional; `aether aetherfox install` / `aether aetherfox uninstall` |

Recommended order:

1. Install Aether Shell, then run `aether setup` (or `aether hypr install` followed by
   `aether doctor`) to link the Hyprland config and check the desktop.
2. Optionally install `aether-sddm-git` and run `aether sddm setup` to select the login theme
   and sync colours, wallpaper and avatar to SDDM. (`aether sddm install` is the manual
   fallback; prefer the package manager.)
3. Optionally run `aether aetherfox install` to put the aetherfox theme into a Firefox profile.

Both companions are optional and independent of each other. `aether browser install` (the
native-messaging hosts used by the Firefox/Zen extensions) is separate from aetherfox. `aether
setup` walks through the Hyprland, aetherfox and SDDM steps; `aether doctor` reports what is
missing or unhealthy afterwards.

## Features

Most imported features cost nothing while unused, so they are simply always available and have no
switch: clipboard history, emoji search, window switching and the keybind viewer in the launcher;
Wallhaven; desktop lyrics; theme packs; the Pomodoro timer and scratchpad; the lock-screen power
confirmation; the Dino game in the notification dock; and MiDnight's dock and Shimeji, which keep
their own **Enabled** switch on their settings pages.

Only features that cost something when switched on keep a `aether.features` flag. Each one has a
toggle on the Nexus page that uses it:

| flag | default | where the switch lives |
|---|---|---|
| `overview` | on | Panels → Taskview |
| `videoWallpaper` | on | Wallpaper & style |
| `badApple` | off | Panels → Utilities |
| `hotspot` | on | Network |
| `btAgent` | on | Connected devices |

Four components genuinely exist in both forks — the audio popout, the workspace overview, the
dock and the clipboard view. Those live under `aether.variants` rather than `aether.features`, because the choice there is
*which* implementation, not whether; their selectors are on the Audio, Taskview, Dock and Services → Clipboard pages
respectively. A fifth, the lock centre, is a genuine dual site but its OP side depends on the
pattern lock this project rejects (D10), so it has no key until that is resolved.

There is no preset layer: every default is static, and the switch on its own page is the only way
to change it.

### Qt applications follow the shell

`plugin/src/Aether/QtTheme/` builds a Qt platform theme, so Qt Widgets applications use the
scheme the shell is displaying instead of a separate palette from KDE or `qtengine`. It reads
`~/.local/state/aether/scheme.json` and re-applies while the apps are running, so a scheme
change reaches them without a restart.

It is opt-in. A system install lands in `${prefix}/lib/qt6/plugins/platformthemes`; for a checkout,
run `./tools/install-qt-theme.sh`, then set the two environment variables in
`~/.config/aether/hypr-user.lua` (not in the shared Hyprland config):

```sh
hl.env("QT_QPA_PLATFORMTHEME", "aether")
hl.env("QT_PLUGIN_PATH", (os.getenv("HOME") or "") .. "/.local/lib/qt6/plugins")
```

It is a plugin, so it is rebuilt with the shell and must be rebuilt after a Qt upgrade —
`install-qt-theme.sh` re-copies the fresh build, and a system install is redone by the package
manager. See D12 in `docs/architecture.md`.

#### Kvantum

If Kvantum is installed and a theme has been chosen with `kvantummanager`, the engine selects it as
the widget style. Kvantum paints from its own theme file and replaces the application palette
during `polish()`, so **its colours win while it is active** — that is deliberate: forcing the
Aether palette back on top leaves Kvantum's backgrounds with text that belongs to a different
theme, which is worse than either.

Qt Quick applications create no `QStyle` and keep the Aether palette, so the shell and its
surfaces stay on the scheme either way.

The style is a setting, not an environment variable: **Look & feel → Qt applications → Widget
style**, stored as `qt.style` in `~/.config/aether/shell.json`. The list is every style
Qt can create on the machine, plus **Automatic**.

Resolution order:

1. `QT_STYLE_OVERRIDE`, if set — Qt applies it after any platform theme, and palette ownership
   follows whatever actually loaded.
2. `qt.style`, when it names an installed style.
3. Kvantum, when `~/.config/Kvantum/kvantum.kvconfig` names a theme that resolves.
4. The style in the CLI's `~/.config/qtengine/config.json`, when that style is installed.
5. Fusion, via the default Qt behaviour.

A value that names a style this machine does not have keeps its value and falls through to the
automatic choice, so uninstalling a style for an afternoon does not rewrite the setting. The
setting cannot live in the CLI's config file: that file is regenerated from a template on every
scheme change, so a choice written there survives only until the next one.

## Installation

The package is on the AUR as [`aether-shell-git`](https://aur.archlinux.org/packages/aether-shell-git):

```sh
yay -S aether-shell-git          # or paru, or your AUR helper of choice
```

It installs the shell to `/etc/xdg/quickshell/aether`, the `aether` command (and
`aether-askpass`) to `/usr/bin`, and the Hyprland reference config to
`/usr/share/aether-shell/hypr`. Everything lives under `aether` paths, so it can coexist with
`caelestia-shell-git`.

The shell is one half of the setup. The other half is the Hyprland config, and one command
installs it:

```sh
aether hypr install
```

It links the package's config into `~/.config/hypr` and moves whatever was there to
`~/.config/hypr.aether-backup.<timestamp>`. Install and backup are confirmed before anything
changes; `-y` / `--yes` skips the prompts for scripts. To put the previous config back later,
run:

```sh
aether hypr restore [BACKUP]
```

`aether hypr restore` uses the newest `~/.config/hypr.aether-backup.*` when `BACKUP` is
omitted. It asks before changing anything unless `-y` / `--yes` is passed, restores the backup
through a staging copy, and removes the restored backup afterwards. A current `~/.config/hypr`
that contains files not created by Aether is moved to
`~/.config/hypr.aether-replaced.<timestamp>` rather than deleted; when it contains only
Aether's symlinks, those are removed. **Do this before using Nexus → Hyprland:** those pages
write `~/.config/aether/hypr-vars.lua`, and only this config reads it. Without it the pages save
settings that never reach Hyprland, and the page says so.

`aether setup` guides you through the Hyprland config, optional aetherfox and optional SDDM
steps (see [Setup, Doctor and Hyprland restore](#setup-doctor-and-hyprland-restore)).

Your own tweaks belong in `~/.config/aether/hypr-user.lua`, which loads last and which
**Nexus → Hyprland → User configuration** edits. Port what you still need from the backup there
and remove the backup with `aether hypr restore` when you are done with it.
[`hypr/README.md`](hypr/README.md) has the layout and the variables the settings pages write.

### From source

<details><summary id="dependencies">Dependencies</summary>

-   `python-materialyoucolor` and `python-pillow` — the in-tree command surface
    (`bin/aether`) uses them for the dynamic palette and wallpaper thumbnails. No
    `caelestia` binary is needed; the subcommands this shell uses live in the checkout.
-   `fuzzel` and `cliphist` — only for deleting one clipboard entry. Searching and copying
    the history is the launcher's own view.
-   [`quickshell-git`](https://quickshell.outfoxxed.me) - this has to be the git version, not the latest tagged version
-   [`hyprmoncfg`](https://github.com/crmne/hyprmoncfg) — optional; the Display page uses it to
    save and apply monitor layouts. Without it, live layout changes still work, but nothing is
    persisted and saved profiles are unavailable.
-   [`swappy`](https://github.com/jtheoof/swappy) — optional; the fallback editor when `aether screenshot` runs outside a shell session.
-   [`tesseract`](https://github.com/tesseract-ocr/tesseract) and a `tesseract-data-*` pack — optional; text recognition in the screenshot editor.
-   [`wl-clipboard`](https://github.com/bugaevc/wl-clipboard) — `wl-copy`, used for clipboard-only screenshots
-   [`ddcutil`](https://github.com/rockowitz/ddcutil)
-   [`brightnessctl`](https://github.com/Hummer12007/brightnessctl)
-   [`app2unit`](https://github.com/Vladimir-csp/app2unit)
-   [`libcava`](https://github.com/LukashonakV/cava)
-   [`networkmanager`](https://gitlab.freedesktop.org/NetworkManager/NetworkManager)
-   [`lm_sensors`](https://github.com/lm-sensors/lm-sensors)
-   [`aubio`](https://github.com/aubio/aubio)
-   [`libpipewire`](https://github.com/PipeWire/pipewire)
-   [`libqalculate`](https://github.com/Qalculate/libqalculate)
-   [`power-profiles-daemon`](https://gitlab.freedesktop.org/upower/power-profiles-daemon)
-   [`protobuf`](https://github.com/protocolbuffers/protobuf) and
    [`openssl`](https://github.com/openssl/openssl) — for Quick Share
-   an input method, if you type in more than one script — `fcitx5` (with `fcitx5-qt`) or
    `ibus`, **with `QT_IM_MODULE` set in the compositor environment** (`env = QT_IM_MODULE,fcitx`
    in Hyprland's config, or `hl.env("QT_IM_MODULE", "fcitx")` in the Lua config). Hyprland does
    not forward text-input-v3 to layer surfaces, so the IME has to go through Qt's own plugin,
    and that variable is read before the shell starts. See trap T66.
-   [`ttf-material-symbols-variable`](https://github.com/google/material-design-icons)
-   [`ttf-rubik-vf`](https://github.com/googlefonts/rubik)
-   [`ttf-cascadia-code-nerd`](https://github.com/ryanoasis/nerd-fonts)
-   `qt6-base`
-   `qt6-declarative`

Build dependencies:

-   [`cmake`](https://gitlab.kitware.com/cmake/cmake)
-   [`ninja`](https://github.com/ninja-build/ninja)
</details>

> [!IMPORTANT]
> The commands below (and in the "Updating" section) assume `$XDG_CONFIG_HOME` is set.
> If it is unset, substitute it with the path to your config folder (typically `~/.config`).

Clone into `$XDG_CONFIG_HOME/quickshell/aether`, then build and install with `cmake`:
```sh
cd $XDG_CONFIG_HOME/quickshell
git clone <this repository> aether

cd aether
cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/
cmake --build build
sudo cmake --install build

# Put the command surface on PATH: Hyprland can only call a name.
./tools/install-cli.sh
```

`~/.local/bin` must be on the session's `PATH` before Hyprland starts: `execs.lua` starts the
shell with `aether`, and the keybinds use the same name.

> [!NOTE]
> `VERSION` and `GIT_REVISION` come from the local checkout — its nearest tag and its `HEAD`.
> A source tree with no `.git` falls back to querying the upstream repository over the
> network. Override either with `-DVERSION=` / `-DGIT_REVISION=` if you need to.

> [!TIP]
> You can customise the installation location via the CMake flags `INSTALL_LIBDIR`, `INSTALL_QMLDIR`, and
> `INSTALL_QSCONFDIR` for the libraries (e.g. the version helper), QML plugin, and Quickshell config directories
> respectively. If you set the `INSTALL_LIBDIR` flag, the `AETHER_LIB_DIR` variable must also be set to
> the same directory in your system's environment.
>
> For example, installing to `~/.config/quickshell/aether` for easy local changes:
>
> ```sh
> mkdir -p ~/.config/quickshell/aether
> cmake -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/ -DINSTALL_QSCONFDIR="$HOME/.config/quickshell/aether"
> cmake --build build
> sudo cmake --install build
> sudo chown -R $USER ~/.config/quickshell/aether
> ```

### Nix

> [!WARNING]
> Limited/no support for NixOS. Proceed at your own risk.

The flake is inherited from upstream and builds, but it is not a full NixOS module or a NixOS
support promise. Run it from GitHub or from a local checkout:

```sh
nix run github:clague/aether-shell
# or, from a local checkout
nix run /path/to/this/repo
```

The package is exposed as `packages.<system>.default` and includes the in-tree command
surface (`bin/aether`); there is no separate CLI package. A Home Manager module is also
available (see [Home Manager Module](#home-manager-module)).

To refresh the locked inputs, run `nix flake update` in the checkout and commit the updated
`flake.lock` if you want to pin the result. This fork does not enable the upstream weekly flake
input bot, which depended on upstream-specific app credentials.

### Development

```sh
./tools/dev-shell.sh          # isolated config and state; never touches a live session
./tools/verify.sh             # every CI gate in one run, prints GREEN or RED
```

The project-owned code sits in `bin/`, `cli/`, `docs/`, `hypr/`, `packaging/`, `tests/` and
`tools/`; everything else is upstream-shaped and kept close to its upstream path so merges stay
cheap. [`docs/README.md`](docs/README.md) has the full split, [`docs/architecture.md`](docs/architecture.md)
the decisions behind it, and [`docs/traps.md`](docs/traps.md) the landmines.

## Components

-   Widget toolkit: [`Quickshell`](https://quickshell.outfoxxed.me)
-   Window manager: [`Hyprland`](https://hyprland.org)
-   Shell code: upstream [`caelestia-dots/shell`](https://github.com/caelestia-dots/shell), with
    [MiDnight Shell](https://github.com/dim-ghub/midnight-shell) as the baseline and
    [OP-Caelestia](https://github.com/OVERxPOWERED/op-caelestia-shell) cherry-picked on top
-   Hyprland side: [`hypr/`](hypr/README.md) in this repository, not a separate dotfiles repo

## Global Shortcuts

All keybinds are accessible via Hyprland [global shortcuts](https://wiki.hypr.land/Configuring/Basics/Binds#dbus-global-shortcuts).

### Available Shortcuts

| Shortcut Name | Description |
|---------------|-------------|
| `aether:controlCenter` | Open control center |
| `aether:launcher` | Toggle launcher |
| `aether:dashboard` | Toggle dashboard |
| `aether:session` | Toggle session menu |
| `aether:sidebar` | Toggle sidebar |
| `aether:utilities` | Toggle utilities panel |
| `aether:emoji` | Open emoji picker |
| `aether:clipboard` | Open clipboard history |
| `aether:windowSwitcher` | Open window switcher |
| `aether:keybinds` | Open keybinds list |
| `aether:wallpaper` | Open wallpaper picker |
| `aether:showall` | Toggle all UI elements |
| `aether:terminal` | Toggle terminal drawer |
| `aether:screenshot` | Click a window for its surface, or drag a region |
| `aether:screenshotFreeze` | Click a window or drag a region on a frozen frame |
| `aether:screenshotClip` | Click a window or drag a region; copy only |
| `aether:screenshotFreezeClip` | Click a window or drag on a frozen frame; copy only |
| `aether:screenshotWindow` | Alias for the same picker |

### Hyprland Keybind Examples

To bind these shortcuts in Hyprland, add to your config:

```conf
# Launcher and UI elements
bind = SUPER, SPACE, global, aether:launcher
bind = SUPER, RETURN, global, aether:launcher
bind = SUPER, S, global, aether:controlCenter

# Added by the forks
bind = SUPER, E, global, aether:emoji
bind = SUPER, V, global, aether:clipboard
bind = SUPER, W, global, aether:windowSwitcher
bind = SUPER, K, global, aether:keybinds
bind = SUPER, B, global, aether:wallpaper
bind = SUPER, T, global, aether:terminal

# Other toggles
bind = SUPER, D, global, aether:dashboard
bind = SUPER, N, global, aether:sidebar
bind = SUPER, M, global, aether:utilities
```

### Screenshots

- `aether screenshot` captures the focused monitor, copies it to the clipboard and caches
  it; the notification can **Open** it in the editor or **Save** it to `~/Pictures/Screenshots`.
- `aether screenshot -r` opens the live picker: **click a window** for its raw surface, or
  **drag** a box for an ordinary composited region. Both open the editor. `-r -f` does the same on
  a frozen frame; `-r "x,y wxh"` skips the picker for a fixed geometry.
- `aether screenshot -w` skips the picker and captures the focused window directly; `-w
  <stableId>` captures a specific one from `hyprctl clients -j`. Both open the editor, like a
  dragged region, and use `grim -T`, so the file is the window's own RGBA surface: no
  wallpaper, blur, rounding or other windows. `--clipboard` copies the framed result instead
  of opening the editor.
- The editor shows the capture at its native resolution and exports at that resolution. It has
  crop, rectangle, arrow, pen, text and mosaic, undo/redo, copy and save. The OCR button reads
  the current image with local `tesseract`, the AI assistant's active vision model, or
  OCR.space; the text can be copied or translated by Google (default, no key), DeepL or
  LibreTranslate. OCR and translation settings live in **Nexus → Desktop → Screenshots**.
- Window captures are rendered macOS-style before they reach the editor or the clipboard:
  transparent padding, rounded corners, a border and a drop shadow. The values follow the
  running Hyprland config: `decoration:rounding`, `general:border_size`,
  `general:col.active_border`, `decoration:shadow:range`, `decoration:shadow:render_power`,
  `decoration:shadow:scale`, `decoration:shadow:offset` and `decoration:shadow:color`.
  Padding follows the shadow extent.
  The shadow reproduces the compositor's own falloff, `alpha = A * (1 - d/range) **
  render_power`, together with Hyprland's linear-light premultiplication of the shadow colour
  (so the low-alpha scheme shadow stays visible in the PNG as it is on screen); the offset
  stretches that falloff on its side instead of shifting a solid block under the window.
  When Hyprland cannot be queried (tests, scripts outside the session), built-in defaults are
  used. The frame is rendered **transparent**, so it drops onto any background and the shadow
  travels in the alpha channel. **Nexus → Desktop → Screenshots** controls this: *Follow the
  window manager* is on by default; switching it off exposes rounding, border width/colour,
  shadow enabled/range/power/offset/colour. The CLI reads the same `aether.windowFrame` block
  from `shell.json`. Region and full-screen captures are not framed.

  Hyprland has no API that renders a window *with its server-side decorations* into an alpha
  buffer: toplevel export explicitly excludes decorations, and workspace/output capture
  includes the desktop background. The frame above is a reconstruction from the values
  Hyprland exposes. Colours accept `rgba(RRGGBBAA)`, `rgba(r, g, b, a)` and `#RRGGBB[AA]`.
- `aether:screenshotWindow` is an alias for the picker, kept for existing binds.
- `aether:screenshotClip` and `aether:screenshotFreezeClip` use the same picker but copy
  instead of opening the editor; a window click copies the raw surface and a drag copies the
  region. They have no default bind.

### Firefox / Zen extensions

- `aether browser install` installs the native-messaging hosts for the Firefox/Zen
  extensions that follow Caelestia: CaelestiaFox and Caelestia Startpage speak to the
  `caelestiafox` host, and caelestia-tab speaks to `caelestia_tab`. The hosts read
  `~/.local/state/aether/scheme.json` and the current wallpaper, so the toolbar theme,
  start page and new-tab background follow Aether live — no Caelestia install or
  `~/.local/state/caelestia` copy is needed.
- Manifests are written under `~/.mozilla/native-messaging-hosts` and
  `~/.config/mozilla/native-messaging-hosts` (plus `~/.zen/native-messaging-hosts` when
  `~/.zen` exists). An existing manifest is kept once as `<name>.json.aether.bak`. Restart
  Firefox or Zen after installing.
- The caelestia-tab media, GitHub and lyrics widgets are not fed by the host; the scheme,
  wallpaper and settings still sync.

### aetherfox

- `aether aetherfox install` installs the separate
  [aetherfox](https://github.com/clague/aetherfox) Firefox UI theme into a Firefox profile. It
  downloads a pinned commit archive, or reads a local checkout with `--source DIR`;
  `--profile PATH` picks a profile and otherwise `FIREFOX_PROFILE` or `profiles.ini` is used.
- It replaces `user.js`, files in `chrome/`, and the system fx-autoconfig files under
  `/usr/lib/firefox`, warning and listing every existing file it is about to overwrite.
  Originals are kept under `~/.local/state/aether/aetherfox/backups` and restored by
  `aether aetherfox uninstall`. Both commands ask for confirmation unless `-y` / `--yes` is
  passed; writing the system files may invoke `sudo`. Restart Firefox afterwards.

### aether-sddm

- The matching login screen is the separate
  [aether-sddm](https://github.com/clague/aether-sddm) repository. **Prefer your package
  manager**: install the AUR package `aether-sddm-git` and configure it with
  `aether sddm setup` (the package also provides `aether-sddm-setup`). Manual installs are not
  tracked, updated or removed by the package manager.
- `aether sddm setup` selects the installed theme, writes `/etc/sddm.conf.d/zz-aether.conf`,
  points Aether's `theme.postHook` and `wallpaper.postHook` in `~/.config/aether/cli.json` at
  the theme, and runs the first sync. It uses the installed `aether-sddm-setup`, or a local
  checkout with `--source DIR`, and otherwise downloads the pinned aether-sddm archive. If you
  select **Aether SDDM** in KDE's Login Screen (SDDM) settings instead, run
  `aether sddm setup --no-sddm-config` so it only wires the postHooks and syncs. `zz-aether.conf`
  takes precedence over KDE's login screen config while it exists. It asks before changing
  anything unless `-y` / `--yes` is passed.
- `aether sddm install` is the manual fallback when you do not install the package. It warns
  that the package manager is preferred, downloads the pinned aether-sddm archive (or takes
  `--source DIR`), then runs the repository's `install.sh`: copies the theme into
  `/usr/share/sddm/themes/aether`, selects it via `zz-aether.conf`, wires the postHooks and runs
  the first sync. It needs `sudo` and confirms before changing anything unless `-y` / `--yes` is
  passed. Remove manually installed theme files and SDDM entries by hand when uninstalling.
- The postHook runs on every scheme or wallpaper change and invokes the theme's sync script as
  root. Sync renders `theme.conf` from `~/.config/aether/templates/sddm-theme.conf` when present
  (otherwise the shipped template) using `~/.local/state/aether/scheme.json`, copies
  `~/.face.icon` / `~/.face` and the current wallpaper or video into the theme, and clears the
  SDDM greeter cache so the next greeter start reads the new files.
- The theme needs `qt6-m3shapes-git`; without the M3Shapes QML module the greeter cannot load
  it. Restart SDDM (`sudo systemctl restart sddm`) or reboot after setup. `aether doctor`
  reports whether the theme and its postHooks are configured.

## Migration from upstream Caelestia

Coming from upstream `caelestia-dots/shell`, your `shell.json` keeps working — every key
below is additive and every one of them has a default. On first start the shell copies
`~/.config/caelestia`, `~/.local/state/caelestia` and `~/.local/share/caelestia` to the
matching `aether` directories once, and leaves the old ones in place.

The Hyprland config is yours and is never rewritten automatically. If it still uses `caelestia:*` global
shortcuts or `~/.config/caelestia/hypr-vars.lua`, update it with the values in
`hypr/` — otherwise the new shell starts but your keybinds and Nexus settings do not reach it. `aether hypr install` links Aether's version after asking and backs the existing directory up; `aether hypr restore` puts that backup back. Add them only if you want to set them
to something other than that default:

```json
"launcher": {
    "favouriteEmojis": [],
    "favouriteClips": []
},
"shimeji": {
    "enabled": false,
    "path": "root:/assets/shimeji/pusheen/",
    "count": 1,
    "autoHide": true,
    "excludedScreens": [],
    "screenCounts": {}
},
"background": {
    "videoWallpaperPaused": false,
    "videoWallpaperSoundEnabled": false,
    "videoWallpaperPauseOnFullscreen": false,
    "videoWallpaperPauseOnTiled": false,
    "videoWallpaperPauseOnAllDisplays": false,
    "videoWallpaperMuteOnMedia": false,
    "desktopLyrics": {
        "enabled": false,
        "autoHide": true,
        "scale": 1.0,
        "position": "bottom-center",
        "alignment": 1,
        "invertColors": false,
        "background": {
            "enabled": false,
            "opacity": 0.7,
            "blur": true
        },
        "shadow": {
            "enabled": true,
            "opacity": 0.7,
            "blur": 0.4
        }
    }
},
"utilities": {
    "quickToggles": [
        { "id": "wallpaper", "enabled": true },
        { "id": "badapple", "enabled": true },
        { "id": "pauseWallpaper", "enabled": true }
    ]
}
```

## Usage

### Shell completion

The package installs bash, zsh and fish completions into their standard system directories.
From a source checkout or another install, load the script directly:

```sh
eval "$(aether completion bash)"          # bash
eval "$(aether completion zsh)"           # zsh, after compinit
aether completion fish | source           # fish
```

Completions cover subcommands, options, scheme names, flavours and variants, and Doctor fix IDs.

You can start the shell by running `aether shell -d` (preferred) or `qs -p . -n -d`.
You may omit `-d` from the command to keep the shell attached to the current terminal if necessary,
though you likely want it to be detached (so it doesn't close when the terminal is closed).

After `aether hypr install`, Hyprland starts the shell on login from `hyprland/execs.lua`, and
the keybinds are already wired.

### Setup, Doctor and Hyprland restore

- `aether setup` prints the current state of the Hyprland config, aetherfox and the SDDM theme,
  asks before continuing, then installs the missing steps one by one (asking before each unless
  `-y` / `--yes` is passed): it links the Hyprland config, offers aetherfox when a Firefox
  profile is found (asks before downloading the pinned archive, then lists overwritten files
  first), and prints the SDDM instructions. Already installed steps are skipped, so it is safe
  to rerun. It does not install the SDDM package or theme for you; after installing
  `aether-sddm-git`, run `aether sddm setup` (or use `aether sddm install` as the manual
  fallback).
- `aether doctor` runs the read-only health checks and prints one line per check with hints and
  any safe fix it offers. Checks cover NetworkManager and Bluetooth, radios, the Bluetooth
  pairing agent, PipeWire/WirePlumber, monitors, duplicate shell instances, saved Wi-Fi
  duplicate profiles, the polkit agent, screen-share portals, the Qt platform theme, cursor
  theme, Wayland environment hints, the Hyprland config, aetherfox, the SDDM theme and
  postHooks, recent crashes, the local plugin build and disk space. It exits non-zero when a
  check reports a problem (`bad`); warnings do not fail the command.
- `aether doctor --json` prints the raw JSON array from `scripts/doctor.py` for scripts and
  keeps the same exit status.
- `aether doctor fix <id> [arg]` runs only the safe fix advertised by a check. Known IDs are
  `rfkill`, `btagent`, `polkit`, `portal`, `audio`, `crashes`, plus `forget <uuid>` and
  `keep <uuid>` for the leftover Wi-Fi profiles that the duplicate-profile check lists. It
  prints the result and exits non-zero if the fix failed. The same checks power **Nexus →
  Doctor**.
- `aether hypr restore [BACKUP] [-y | --yes]` restores `~/.config/hypr` from a backup made by
  `aether hypr install`. Without `BACKUP` it chooses the newest
  `~/.config/hypr.aether-backup.*`; an explicit name/path is accepted only when it is such a
  backup directory under `~/.config` (not a symlink), so arbitrary paths are refused.
  It shows the plan and asks first unless `-y` / `--yes` is passed, copies the backup to a
  staging path before swapping, moves a current config containing non-Aether files to
  `~/.config/hypr.aether-replaced.<timestamp>` instead of deleting them, removes only
  Aether-owned symlinks when the current config is Aether's, and removes the restored backup
  after success. A backup overlapping the target is refused.

```sh
aether setup
aether doctor
aether doctor --json
aether doctor fix audio
aether hypr restore -y
```

### Shortcuts/IPC

All keybinds are accessible via Hyprland [global shortcuts](https://wiki.hypr.land/Configuring/Basics/Binds#dbus-global-shortcuts).
If you copied the Hyprland config from [`hypr/`](hypr/README.md), the keybinds are already
configured for you. Otherwise,
[`hypr/hyprland/keybinds.lua`](hypr/hyprland/keybinds.lua) shows how to call one.

All IPC commands can be accessed via `aether shell ...`, for example:

```sh
aether shell mpris getActive trackTitle
```

You can view the list of available IPC commands by running `aether shell -s`.

### PFP/Wallpapers

The profile picture for the dashboard is read from the file `~/.face`. You can set it by clicking it in the dashboard,
or by manually copying or symlinking your image to the path.

The wallpapers for the wallpaper switcher are read from `~/Pictures/Wallpapers`
by default. To change it, modify `paths.wallpaperDir` in `~/.config/aether/shell.json`.

To set the wallpaper, you can type `>wallpaper` in the launcher to open the wallpaper switcher.
Alternatively, you can also use `aether wallpaper -f <path_to_wallpaper>` to set the wallpaper directly.
Use `aether wallpaper -h` for more info about this command.

## Updating

With the AUR package, reinstall it:

```sh
yay -S aether-shell-git
```

From a clone, pull and rebuild the same way you installed it:

```sh
cd $XDG_CONFIG_HOME/quickshell/aether
git pull
cmake --build build
sudo cmake --install build
```

Restart the shell afterwards with `aether shell -r -d`, which kills the running instance and
starts the new one. Then run `aether doctor` to check the updated install. `aether hypr install`
is idempotent; rerun it if the Hyprland config warning appears.

### Releases and the stable branch

Releases are GitHub tags matching `v*`. Pushing such a tag runs the release workflow, which
builds and publishes two source archives on the GitHub release:

- `aether-shell-v<version>.tar.gz` — the tagged tree with a `REVISION` file containing the
  commit SHA (VCS/CI metadata, build and cache directories, Nix files and lockfiles are left out
  of the archive);
- `aether-shell-latest.tar.gz` — a copy of the same archive for the latest tag.

The same workflow force-updates the `stable` branch to the tagged commit. `aether-shell-git` on
the AUR tracks `main`, not `stable`. To build from the latest release instead of `main`, clone
`stable` or download the release tarball and build it with the same CMake commands as
[From source](#from-source):

```sh
git clone --branch stable https://github.com/clague/aether-shell.git
```

There are no prebuilt binaries on the release page.

## Uninstalling

Before removing the package, undo the Hyprland links if you installed them. `aether hypr
restore` puts the previous `~/.config/hypr` back (and asks for confirmation unless `-y` /
`--yes` is passed); if you want to keep Aether's current config as your own, copy it out before
removing the package. Otherwise Hyprland starts with symlinks pointing at deleted files. The
AUR package's pre-remove message repeats this warning.

With the package: `sudo pacman -Rns aether-shell-git`. Your settings in `~/.config/aether`,
`~/.local/state/aether` and `~/.local/share/aether` are not touched, so a reinstall picks them
up again; delete those three directories yourself if you want a clean slate. The optional
companions uninstall separately: `aether aetherfox uninstall` restores the Firefox files it
replaced, and `aether-sddm-git` can be removed with SDDM config and postHook entries cleaned up
by you. A manual `aether sddm install` is not owned by the package manager; remove
`/usr/share/sddm/themes/aether`, `/etc/sddm.conf.d/zz-aether.conf` and the postHook entries by
hand.

From source, `cmake --install` writes no manifest that can be replayed, so removal is manual:
delete the clone at `$XDG_CONFIG_HOME/quickshell/aether` and the files listed in
`build/install_manifest.txt`.

> [!CAUTION]
> Do not run any script that offers to "clean" the install by removing a config directory or
> killing every Quickshell process. `~/.config/aether` holds *your* settings, not the
> shell's code, and a blanket kill takes down whatever else you are running. Nothing in this
> repository does either, and nothing added to it should.

## Configuring

All configuration options belong in `~/.config/aether/shell.json`. This file is _not_ created by
default; you must create it manually. Options that you omit from the config file will use their default
values.

### The Aether section

`aether` is the only part of the schema that is not upstream's. It holds the cost-bearing feature
flags and the fork variants described under [Features](#features):

```json
{
    "aether": {
        "features": {
            "overview": true,
            "videoWallpaper": true,
            "badApple": false,
            "hotspot": true,
            "btAgent": true
        },
        "variants": {
            "audioPopout": "op",
            "overview": "midnight",
            "dock": "midnight"
        }
    }
}
```

Every flag is an ordinary setting with the default shown above. A value you set explicitly stays
set; there is no preset to re-resolve it. Settings the feature does not need are absent from the
schema and produce a warning rather than being silently ignored.

Where there is something to create, a flag prevents it being created rather than hiding it — with
`overview` off the overlay is never built, not merely invisible. A few flags gate only a control's
visibility, where nothing separate exists to create.

`aether` is global. Per-monitor overrides do not apply to it, because a feature flag per monitor is
meaningless.

### AI assistant

Configure the provider in **Nexus → Panels → AI Assistant**: local Ollama, OpenRouter,
OpenClaw, or any OpenAI-compatible endpoint with your own URL and key. The model chip in the
assistant lists the models the endpoint reports; the fallback model field in the same settings
section covers endpoints that do not expose a model list.

### Per-monitor configuration

You can configure per-monitor options in `~/.config/aether/monitors/<monitor_name>/shell.json`.
List the names of your available monitors by running:

```sh
hyprctl monitors -j | jq -r '.[].name'
```

Options set in these files will **override** the respective options in the global config. Any options not present in
per-monitor configs will inherit their values from the global config.


For example, to automatically hide the bar on the monitor named `DP-1`:

**`~/.config/aether/monitors/DP-1/shell.json`**

```json
{
    "bar": {
        "persistent": false
    }
}
```

> [!NOTE]
> Not all options respect per-monitor overrides. Most notably, the following options will only read
> from the global config, and ignore the respective option in per-monitor config files.
>
> <details><summary>Ignored options</summary>
>
> - `appearance` (`anim`, `transparency`)
> - `general` (`logo`, `apps`, `idle`, `battery`)
> - `bar.workspaces` (`perMonitorWorkspaces`, `specialWorkspaceIcons`, `windowIcons`, `wsIcons`)
> - `bar.tray` (`iconSubs`, `hiddenIcons`)
> - `dashboard` (`mediaUpdateInterval`, `resourceUpdateInterval`)
> - `launcher` (`specialPrefix`, `actionPrefix`, `calcPrefix`, `aiPrefix`, `enableDangerousActions`, `vimKeybinds`,
>   `favouriteApps`, `hiddenApps`, `actions`)
> - `launcher.useFuzzy` (`apps`, `actions`, `schemes`, `variants`, `wallpapers`)
> - `notifs` (`expire`, `fullscreen`, `defaultExpireTimeout`, `fullscreenExpireTimeout`, `actionOnClick`)
> - `lock` (`enabled`, `enableFprint`, `maxFprintTries`, `enableFaceAuth`, `faceAuthProvider`, `maxFaceAuthTries`, `triggerFaceAuthOnWake`, `lockOnStartup`)
> - `nexus` (`networkRescanInterval`)
> - `utilities.gameMode` (all)
> - `utilities.toasts` (all except `fullscreen`)
> - `utilities.vpn` (`enabled`, `provider`)
> - `services` (`weatherLocation`, `useFahrenheit`, `useFahrenheitPerformance`, `useTwelveHourClock`,
>   `gpuType`, `visualiserBars`, `audioIncrement`, `brightnessIncrement`, `maxVolume`, `smartScheme`,
>   `defaultPlayer`, `playerAliases`, `lyricsBackend`)
> - `paths` (`wallpaperDir`, `lyricsDir`)>> </details>

### Hyprland config

The shell keeps the Hyprland-side settings it owns in `~/.config/aether/hypr-vars.lua`, the
override table that the dotfiles' `hyprland.lua` merges into `variables`. Nexus writes only the
keys you changed; clearing a key (the trash icon on a row) restores the value from
`~/.config/hypr/variables.lua`.

Some options need variables that upstream's `variables.lua` does not define — the gaps/border and
opacity ones exist there already, but glass, motion and the overview blur rule do not. The complete
config files (full copies with those additions merged in, not fragments) live in `hypr/`:

| path | goes into |
|---|---|
| `hypr/hyprland.lua` | `~/.config/hypr/hyprland.lua` |
| `hypr/variables.lua` | `~/.config/hypr/variables.lua` |
| `hypr/hyprland/` | `~/.config/hypr/hyprland/` |
| `hypr/utils/` | `~/.config/hypr/utils/` |
| `hypr/scheme/default.lua` | `~/.config/hypr/scheme/default.lua` |

The tree carries every module that consumes a variable Nexus writes, so the Hyprland settings
pages work against it as-is. Copy it over the dotfiles checkout, leaving the user-owned
`hypr-user.lua` and `hyprmoncfg-monitors.lua` in place. Keep it in sync with that checkout;
`hypr/README.md` maps every Nexus setting to the key it writes. If a key is missing the
setting still applies live, it just does not survive a Hyprland restart.

### Example configuration

> [!WARNING]
> The example configuration includes **ALL** configuration options in `shell.json`. It is
> **not** recommended to copy and paste this entire configuration into `shell.json`,
> as options or their default values may change across updates, resulting in a stale config.
>
> This is meant to serve as a reference of all the available options, and you should
> <ins>only add the ones you want to change</ins> to `shell.json`.

<details><summary>Example config</summary>

```json
{
    "ai": {
        "activeOllamaModel": "llama3",
        "activeProvider": "ollama",
        "customApiKey": "",
        "customModel": "",
        "customUrl": "",
        "defaultOllamaModel": "llama3",
        "defaultProvider": "ollama",
        "enableCelestialMode": false,
        "enableCustom": false,
        "enableOllama": true,
        "enableOpenClaw": false,
        "enableOpenRouter": false,
        "ollamaModel": "llama3",
        "ollamaUrl": "http://localhost:11434",
        "openClawModel": "openclaw/default",
        "openClawToken": "",
        "openClawUrl": "http://127.0.0.1:18789",
        "openRouterApiKey": "",
        "openRouterModel": "openrouter/auto",
        "openRouterUrl": "https://openrouter.ai/api/v1",
        "recentModels": [],
        "saveChatHistory": true,
        "snapToDefaultOllama": true
    },
    "appearance": {
        "anim": {
            "durations": {
                "scale": 1
            }
        },
        "deformScale": 1,
        "font": {
            "body": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 16,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 12,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                }
            },
            "clock": "Rubik",
            "headline": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 32,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 28,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 24,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                }
            },
            "icon": {
                "extraLarge": {
                    "family": "",
                    "italic": false,
                    "size": 36,
                    "vaxes": {},
                    "weight": 400
                },
                "family": "Material Symbols Rounded",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 24,
                    "vaxes": {},
                    "weight": 400
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 18,
                    "vaxes": {},
                    "weight": 400
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 15,
                    "vaxes": {},
                    "weight": 400
                }
            },
            "label": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 12,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 11,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 400
                }
            },
            "mono": {
                "family": "CaskaydiaCove NF",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 16,
                    "vaxes": {},
                    "weight": 400
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {},
                    "weight": 400
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 12,
                    "vaxes": {},
                    "weight": 400
                }
            },
            "scale": 1,
            "title": {
                "family": "GoogleSansFlex",
                "large": {
                    "family": "",
                    "italic": false,
                    "size": 22,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "medium": {
                    "family": "",
                    "italic": false,
                    "size": 16,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                },
                "small": {
                    "family": "",
                    "italic": false,
                    "size": 14,
                    "vaxes": {
                        "ROND": 25
                    },
                    "weight": 500
                }
            },
            "workspaces": "Rubik"
        },
        "padding": {
            "scale": 1
        },
        "pitchBlack": false,
        "rounding": {
            "scale": 1
        },
        "spacing": {
            "scale": 1
        },
        "transparency": {
            "base": 0.85,
            "enabled": false,
            "layers": 0.4
        }
    },
    "audio": {
        "sounds": {
            "cameraClick": true,
            "chargingStarted": true,
            "disabledNotifApps": [],
            "effectTick": true,
            "enabled": true,
            "lock": true,
            "lowBattery": true,
            "notificationSound": "Iapetus.wav",
            "notificationVolume": 1,
            "screenRecord": true,
            "sfxVolume": 1,
            "unlock": true
        }
    },
    "general": {
        "logo": "",
        "showOverFullscreen": false,
        "mediaGifSpeedAdjustment": 300,
        "sessionGifSpeed": 0.7,
        "apps": {
            "terminal": ["foot"],
            "audio": ["pwvucontrol"],
            "playback": ["mpv"],
            "explorer": ["thunar"]
        },
        "idle": {
            "lockBeforeSleep": true,
            "inhibitWhenAudio": true,
            "inhibitWhenCharging": false,
            "timeouts": [
                {
                    "timeout": 180,
                    "idleAction": "lock",
                    "inhibitWhenAudio": false,
                    "inhibitWhenCharging": false,
                    "respectInhibitors": true
                },
                {
                    "timeout": 300,
                    "idleAction": "dpms off",
                    "returnAction": "dpms on"
                },
                {
                    "timeout": 600,
                    "idleAction": ["suspendThenHibernate"]
                }
            ]
        },
        "battery": {
            "warnLevels": [
                {
                    "level": 20,
                    "title": "Low battery",
                    "message": "You might want to plug in a charger",
                    "icon": "battery_android_frame_2"
                },
                {
                    "level": 10,
                    "title": "Did you see the previous message?",
                    "message": "You should probably plug in a charger <b>now</b>",
                    "icon": "battery_android_frame_1"
                },
                {
                    "level": 5,
                    "title": "Critical battery level",
                    "message": "PLUG THE CHARGER RIGHT NOW!!",
                    "icon": "battery_android_alert",
                    "critical": true
                }
            ],
            "criticalLevel": 3
        }
    },
    "background": {
        "desktopClock": {
            "background": {
                "blur": true,
                "enabled": false,
                "opacity": 0.7
            },
            "enabled": false,
            "invertColors": false,
            "position": "bottom-right",
            "scale": 1,
            "shadow": {
                "blur": 0.4,
                "enabled": true,
                "opacity": 0.7
            }
        },
        "desktopLyrics": {
            "alignment": 1,
            "autoHide": true,
            "background": {
                "blur": true,
                "enabled": false,
                "opacity": 0.7
            },
            "enabled": false,
            "invertColors": false,
            "position": "bottom-center",
            "scale": 1,
            "shadow": {
                "blur": 0.4,
                "enabled": true,
                "opacity": 0.7
            }
        },
        "enabled": true,
        "videoWallpaperMuteOnMedia": false,
        "videoWallpaperPauseOnAllDisplays": false,
        "videoWallpaperPauseOnFullscreen": false,
        "videoWallpaperPauseOnTiled": false,
        "videoWallpaperPaused": false,
        "videoWallpaperSoundEnabled": false,
        "visualiser": {
            "autoHide": true,
            "blur": false,
            "enabled": false,
            "renderer": "gpu",
            "rounding": 1,
            "spacing": 1,
            "centerGap": 0.2
        },
        "wallpaperEnabled": true
    },
    "bar": {
        "activeWindow": {
            "compact": false,
            "inverted": false,
            "showOnHover": true
        },
        "clock": {
            "background": false,
            "showDate": false,
            "showIcon": true
        },
        "dock": {
            "monitorCenter": true,
            "recolourIcons": false
        },
        "dragThreshold": 20,
        "peripheralBatteryExcluded": [],
        "statusIcons": [
            {
                "id": "lockStatus",
                "enabled": true
            },
            {
                "id": "audio",
                "enabled": false
            },
            {
                "id": "microphone",
                "enabled": false
            },
            {
                "id": "kbLayout",
                "enabled": false
            },
            {
                "id": "network",
                "enabled": true
            },
            {
                "id": "bluetooth",
                "enabled": true
            },
            {
                "id": "battery",
                "enabled": true
            },
            {
                "id": "peripheralBattery",
                "enabled": false
            },
            {
                "id": "notifications",
                "enabled": true
            }
        ],
        "tray": {
            "background": false,
            "compact": false,
            "hiddenIcons": [],
            "iconSubs": [],
            "recolour": false
        },
        "workspaces": {
            "activeIndicator": true,
            "activeLabel": " \udb82\udfaf",
            "activeTrail": false,
            "capitalisation": "preserve",
            "label": "\uf444 ",
            "maxWindowIcons": 5,
            "occupiedBg": false,
            "occupiedLabel": " \udb82\udfaf",
            "perMonitorWorkspaces": true,
            "showWindows": true,
            "showWindowsOnSpecialWorkspaces": true,
            "shown": 5,
            "specialWorkspaceIcons": [],
            "useIcon": true,
            "windowIcons": [
                {
                    "icon": "sports_esports",
                    "regex": "steam(_app_(default|[0-9]+))?"
                }
            ],
            "wsIcons": []
        }
    },
    "border": {
        "rounding": 25,
        "smoothing": 20,
        "thickness": 10,
        "screenRounding": 0
    },
    "dashboard": {
        "colorizeMediaGif": true,
        "dragThreshold": 50,
        "enabled": true,
        "mediaUpdateInterval": 500,
        "performance": {
            "showBattery": true,
            "showCpu": true,
            "showGpu": true,
            "showMemory": true,
            "showNetwork": true,
            "showStorage": true
        },
        "profilePicShape": 9,
        "resourceUpdateInterval": 1000,
        "showDashboard": true,
        "showHyprlandSplash": false,
        "showMedia": true,
        "showOnHover": true,
        "showPerformance": true,
        "showTerminal": true,
        "showWeather": true
    },
    "enabled": true,
    "general": {
        "apps": {
            "audio": [
                "pavucontrol"
            ],
            "explorer": [
                "thunar"
            ],
            "playback": [
                "mpv"
            ],
            "terminal": [
                "foot"
            ]
        },
        "battery": {
            "criticalLevel": 3,
            "warnLevels": [
                {
                    "icon": "battery_android_frame_2",
                    "level": 20,
                    "message": "You might want to plug in a charger",
                    "title": "Low battery"
                },
                {
                    "icon": "battery_android_frame_1",
                    "level": 10,
                    "message": "You should probably plug in a charger <b>now</b>",
                    "title": "Did you see the previous message?"
                },
                {
                    "critical": true,
                    "icon": "battery_android_alert",
                    "level": 5,
                    "message": "PLUG THE CHARGER RIGHT NOW!!",
                    "title": "Critical battery level"
                }
            ]
        },
        "idle": {
            "inhibitWhenAudio": true,
            "lockBeforeSleep": true,
            "timeouts": [
                {
                    "idleAction": "lock",
                    "timeout": 180
                },
                {
                    "idleAction": "dpms off",
                    "returnAction": "dpms on",
                    "timeout": 300
                },
                {
                    "idleAction": [
                        "loginctl",
                        "suspend"
                    ],
                    "timeout": 600
                }
            ]
        },
        "logo": "",
        "mediaGifSpeedAdjustment": 300,
        "sessionGifSpeed": 0.7,
        "showOverFullscreen": false
    },
    "launcher": {
        "actionPrefix": ">",
        "aiPrefix": "?",
        "calcPrefix": "=",
        "actions": [
            {
                "command": [
                    "autocomplete",
                    "calc"
                ],
                "description": "Do simple math equations (powered by Qalc)",
                "icon": "calculate",
                "name": "Calculator"
            },
            {
                "command": [
                    "autocomplete",
                    "scheme"
                ],
                "description": "Change the current colour scheme",
                "icon": "palette",
                "name": "Scheme"
            },
            {
                "command": [
                    "autocomplete",
                    "wallpaper"
                ],
                "description": "Change the current wallpaper",
                "icon": "image",
                "name": "Wallpaper"
            },
            {
                "command": [
                    "autocomplete",
                    "variant"
                ],
                "description": "Change the current scheme variant",
                "icon": "colors",
                "name": "Variant"
            },
            {
                "command": [
                    "aether",
                    "wallpaper",
                    "-r"
                ],
                "description": "Switch to a random wallpaper",
                "icon": "casino",
                "name": "Random"
            },
            {
                "command": [
                    "setMode",
                    "light"
                ],
                "description": "Change the scheme to light mode",
                "icon": "light_mode",
                "name": "Light"
            },
            {
                "command": [
                    "setMode",
                    "dark"
                ],
                "description": "Change the scheme to dark mode",
                "icon": "dark_mode",
                "name": "Dark"
            },
            {
                "command": [
                    "loginctl",
                    "poweroff"
                ],
                "dangerous": true,
                "description": "Shutdown the system",
                "icon": "power_settings_new",
                "name": "Shutdown"
            },
            {
                "command": [
                    "loginctl",
                    "reboot"
                ],
                "dangerous": true,
                "description": "Reboot the system",
                "icon": "cached",
                "name": "Reboot"
            },
            {
                "command": [
                    "hyprctl",
                    "dispatch",
                    "exit"
                ],
                "dangerous": true,
                "description": "Log out of the current session",
                "icon": "exit_to_app",
                "name": "Logout"
            },
            {
                "command": [
                    "loginctl",
                    "lock-session"
                ],
                "description": "Lock the current session",
                "icon": "lock",
                "name": "Lock"
            },
            {
                "command": [
                    "loginctl",
                    "suspend"
                ],
                "description": "Suspend then hibernate",
                "icon": "bedtime",
                "name": "Sleep"
            },
            {
                "command": [
                    "aether",
                    "shell",
                    "nexus",
                    "open"
                ],
                "description": "Configure the shell",
                "icon": "settings",
                "name": "Settings"
            },
            {
                "command": [
                    "autocomplete",
                    "emoji"
                ],
                "description": "Pick an emoji to copy",
                "icon": "emoji_emotions",
                "name": "Emoji"
            },
            {
                "command": [
                    "autocomplete",
                    "clipboard"
                ],
                "description": "View clipboard history",
                "icon": "content_paste",
                "name": "Clipboard"
            },
            {
                "command": [
                    "autocomplete",
                    "windows"
                ],
                "description": "Switch to another window",
                "enabled": true,
                "icon": "apps",
                "name": "Windows"
            },
            {
                "command": [
                    "autocomplete",
                    "keybinds"
                ],
                "description": "View all keybinds",
                "icon": "keyboard",
                "name": "Keybinds"
            }
        ],
        "dragThreshold": 50,
        "enableDangerousActions": false,
        "enabled": true,
        "favouriteApps": [],
        "favouriteClips": [],
        "favouriteEmojis": [],
        "hiddenApps": [],
        "maxShown": 7,
        "maxWallpapers": 9,
        "showOnHover": false,
        "specialPrefix": "@",
        "useFuzzy": {
            "actions": false,
            "apps": false,
            "clipboard": false,
            "emoji": false,
            "schemes": false,
            "variants": false,
            "wallpapers": false
        },
        "vimKeybinds": false
    },
    "lock": {
        "enabled": true,
        "hidden": false,
        "useWallpaper": false,
        "enableFprint": true,
        "hideNotifs": false,
        "maxFprintTries": 3,
        "profilePicShape": 12,
        "recolourLogo": true,
        "enableFaceAuth": true,
        "faceAuthProvider": "Howdy",
        "maxFaceAuthTries": 3,
        "triggerFaceAuthOnWake": true
    },
    "nexus": {
        "networkRescanInterval": 15000,
        "wallpapersPerRow": 4
    },
    "notifs": {
        "actionOnClick": false,
        "clearThreshold": 0.3,
        "defaultExpireTimeout": 5000,
        "expandThreshold": 20,
        "expire": true,
        "fullscreen": "on",        "fullscreenExpireTimeout": 2000,
        "groupPreviewNum": 3,
        "openExpanded": false
    },
    "osd": {
        "enableBrightness": true,
        "enableMicrophone": false,
        "enabled": true,
        "hideDelay": 2000,
        "showOnHover": true
    },
    "paths": {
        "cacheDir": "/home/dim/.cache/aether",
        "lockNoNotifsPic": "root:/assets/dino.png",
        "lyricsDir": "/home/dim/Music/Lyrics/",
        "mediaGif": "root:/assets/bongocat.gif",
        "noNotifsPic": "root:/assets/dino.png",
        "sessionGif": "root:/assets/kurukuru.gif",
        "wallpaperDir": "/home/dim/Pictures/Wallpapers"
    },
    "services": {
        "audioIncrement": 0.1,
        "brightnessIncrement": 0.1,
        "defaultPlayer": "Spotify",
        "gpuType": "",
        "lyricsBackend": "Auto",
        "maxVolume": 1,
        "playerAliases": [
            {
                "from": "com.github.th_ch.youtube_music",
                "to": "YT Music"
            }
        ],
        "smartScheme": true,
        "useFahrenheit": true,
        "useFahrenheitPerformance": false,
        "useTwelveHourClock": true,
        "visualiserBars": 60,
        "weatherLocation": ""    },    "session": {
        "commands": {
            "hibernate": [
                "loginctl",
                "hibernate"
            ],
            "logout": [
                "hyprctl",
                "dispatch",
                "exit"
            ],
            "reboot": [
                "loginctl",
                "reboot"
            ],
            "shutdown": [
                "loginctl",
                "poweroff"
            ],
            "lock": [
                "loginctl",
                "lock-session"
            ]
        },
        "dragThreshold": 30,
        "enabled": true,
        "icons": {
            "hibernate": "downloading",
            "logout": "logout",
            "reboot": "cached",
            "shutdown": "power_settings_new",
            "lock": "lock"
        },
        "vimKeybinds": false
    },
    "shimeji": {
        "autoHide": true,
        "count": 1,
        "enabled": true,
        "excludedScreens": [],
        "path": "root:/assets/shimeji/pusheen/",
        "screenCounts": {}
    },
    "sidebar": {
        "enabled": true,
        "showOnHover": false,
        "minHoverThreshold": 200,
        "dragThreshold": 80
    },
    "utilities": {
        "enabled": true,
        "maxToasts": 4,
        "showOnHover": true,
        "quickToggles": [
            {
                "enabled": true,
                "id": "wifi"
            },
            {
                "enabled": true,
                "id": "bluetooth"
            },
            {
                "enabled": true,
                "id": "quickshare"
            },
            {
                "enabled": true,
                "id": "mic"
            },
            {
                "enabled": true,
                "id": "settings"
            },
            {
                "enabled": true,
                "id": "gameMode"
            },
            {
                "enabled": true,
                "id": "dnd"
            },
            {
                "enabled": false,
                "id": "vpn"
            },
            {
                "enabled": true,
                "id": "wallpaper"
            },
            {
                "enabled": true,
                "id": "badapple"
            }
        ],
        "gameMode": {
            "autoEnable": true,
            "autoEnableRegexes": [],
            "disableDesktopLyrics": true,
            "disableShimeji": true,
            "disableShellTransparency": true,
            "disableToastTransparency": true,
            "disableVisualizer": true,
            "options": {
                "animations:enabled": 0,
                "decoration:shadow:enabled": 0,
                "decoration:blur:enabled": 0,
                "general:gaps_in": 0,
                "general:gaps_out": 0,
                "general:border_size": 1,
                "decoration:rounding": 0,
                "decoration:active_opacity": 1,
                "decoration:inactive_opacity": 1,
                "decoration:fullscreen_opacity": 1,
                "general:allow_tearing": 1
            }
        },
        "toasts": {
            "audioInputChanged": true,
            "audioOutputChanged": true,
            "capsLockChanged": true,
            "chargingChanged": true,
            "configLoaded": true,
            "dndChanged": true,
            "fullscreen": "off",
            "gameModeChanged": true,
            "kbLayoutChanged": true,
            "kbLimit": true,
            "nowPlaying": false,
            "numLockChanged": true,
            "transparency": false,
            "transparencyBase": 0.85,
            "vpnChanged": true
        },
        "vpn": {
            "enabled": false,
            "provider": []
        }
    },
    "winfo": {}
}
```

</details>

### Advanced configuration

> [!CAUTION]
> Do NOT change any of these options unless you know what you are doing. These options control the
> tokens used internally within the shell, and can cause visual issues if modified incorrectly.
> The available options may change or be removed without notice across versions.

A separate `~/.config/aether/shell-tokens.json` file allows editing the internal tokens without
touching the source code of the shell. These tokens affect the dimensions and appearance of visual elements,
including individual rounding, spacing, padding, font size, animation durations and curves, and the sizes of
certain components. The appearance scale values in `shell.json` are multiplied against these base
token values to produce the final computed values.

Per-monitor token overrides are also available at
`~/.config/aether/monitors/<monitor_name>/shell-tokens.json`.

### Home Manager Module

For NixOS users, a Home Manager module is also available.

<details><summary><code>home.nix</code></summary>

```nix
programs.caelestia = {
  enable = true;
  systemd = {
    enable = false; # if you prefer starting from your compositor
    target = "graphical-session.target";
    environment = [];
  };
  settings = {
    bar.statusIcons = [
      { id = "lockStatus"; enabled = true; }
      { id = "network"; enabled = true; }
      { id = "bluetooth"; enabled = true; }
      { id = "battery"; enabled = false; }
    ];
    paths.wallpaperDir = "~/Images";
  };
  cli = {
    enable = true; # Also puts the aether command on PATH
    settings = {
      theme.enableGtk = false;
    };
  };
};
```

The module automatically adds the shell to the path with **full functionality**. The CLI is not required; however, you can enable and configure it.

</details>

## FAQ

### Need help or support?

Open an issue at [clague/aether-shell/issues](https://github.com/clague/aether-shell/issues).
Bugs that also reproduce on a stock install of one of the upstreams are usually best reported
upstream; those projects have their own trackers.

### The shell stutters or tears!

Most of the time that is VRR. It is a setting: **Nexus → Hyprland → Variables → Variable refresh
rate**, which writes the override to `~/.config/aether/hypr-vars.lua`. To do it by hand, add to
`~/.config/aether/hypr-user.lua`:

```lua
hl.config({ misc = { vrr = 0 } })
```

### How do I enable blur for the Polkit dialog?

The dialog is a layer surface named `aether-polkit`. Add to `~/.config/aether/hypr-user.lua`:

```lua
hl.layer_rule({ match = { namespace = "aether-polkit" }, blur = true, ignore_alpha = 0.1 })
```

### I want to make my own changes to the hyprland config!

`~/.config/hypr` is yours; the shell only writes `~/.config/aether/hypr-vars.lua` during normal
use. `aether hypr install` links Aether's config into it only after asking and moves the old
directory to a backup; `aether hypr restore [BACKUP]` puts that backup back safely. The
hypr-vars file is merged over `variables.lua`. For anything the settings pages do not cover,
edit `~/.config/aether/hypr-user.lua`: it is loaded after the modules, and it is also the file
**Nexus → Hyprland → User configuration** opens.

### I want to make my own changes to other stuff!

See the [installation](#installation) section — the shell runs from a clone, so editing it
is editing the source.

### I want to disable \_\_\_ feature!

Most of what the two forks added is a flag under `aether.features` — see
[Features](#features), or open the feature's own settings page. Everything else is under
[configuring](#configuring). If there is no corresponding option, make a feature request.
### How do I make my colour scheme change to match my wallpaper?

Set a wallpaper via `>wallpaper` in the launcher or `aether wallpaper`, and set the scheme to the dynamic scheme via
`>scheme` in the launcher or `aether scheme set`, e.g.:

```sh
aether wallpaper -f <path_to_wallpaper>
aether scheme set -n dynamic
```

### My wallpapers aren't showing up in the launcher!

The launcher pulls wallpapers from `~/Pictures/Wallpapers` by default. You can change this in the config. Additionally,
the launcher only shows an odd number of wallpapers at one time. If you only have 2 wallpapers, consider getting more
(or just putting one).

## Credits

This shell is a merge of three GPL-3.0 projects, and everything below the Aether layer is
their work:

-   [caelestia-dots/shell](https://github.com/caelestia-dots/shell) — the upstream this
    tracks. Merged, never rebased onto.
-   [dim-ghub/midnight-shell](https://github.com/dim-ghub/midnight-shell) — the baseline.
    The launchers, the wallpaper engine, the bar work, the clipboard and emoji pickers,
    QuickShare, the games, and most of what is listed under Features.
-   [OVERxPOWERED/op-caelestia-shell](https://github.com/OVERxPOWERED/op-caelestia-shell) —
    the overview, the dock, the theme manager, the hotspot and Bluetooth agent work.

`docs/provenance.md` records which files came from where, file by file.

Thanks to the Hyprland Discord community (especially the homies in #rice-discussion) for all the help and suggestions
for improving these dots!

A special thanks to [@outfoxxed](https://github.com/outfoxxed) for making Quickshell and the effort put into fixing issues
and implementing various feature requests.

Another special thanks to [@end_4](https://github.com/end-4) for his [config](https://github.com/end-4/dots-hyprland)
which helped me a lot with learning how to use Quickshell.

Finally, another thank you to all the configs I took inspiration from (only one for now):

-   [Axenide/Ax-Shell](https://github.com/Axenide/Ax-Shell)
