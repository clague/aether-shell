# Aether SDDM theme

Aether's login screen, forked from Caelestia SDDM Minimalist V2 (`caelestia-sddm`). It keeps the
Minimalist V2 layout and adds:

- Scheme, wallpaper and avatar synced from Aether (`~/.local/state/aether`, `~/.config/aether`).
- The lock screen's password animation: every new dot starts as a random Material 3 shape, pops
  in, then morphs into a circle.
- `theme.conf` rendered directly from `~/.local/state/aether/scheme.json`, so Aether's CLI needs
  no SDDM-specific template for the colors.

## Install

From the Aether checkout, as your desktop user (the script re-executes itself with sudo):

```sh
./tools/install-sddm-theme.sh
```

It installs to `/usr/share/sddm/themes/aether`, selects it via
`/etc/sddm.conf.d/zz-aether.conf` (sorted after the `caelestia` package's drop-in), updates
`theme.postHook` / `wallpaper.postHook` in `~/.config/aether/cli.json`, and runs the first sync.

Restart SDDM or reboot after installing:

```sh
sudo systemctl restart sddm
```

The old `caelestia` theme is left in place as a fallback; switching back is changing `Current=` in
`/etc/sddm.conf.d/zz-aether.conf` (or removing that file).

## How sync works

`scripts/sync.sh` runs as root through Aether's `cli.json` postHook after every scheme or wallpaper
change. It:

1. Renders `theme.conf` from `~/.config/aether/templates/sddm-theme.conf` if present, otherwise
   from `theme.conf.template` in this directory, filling `{{ <colour>.hex }}` from
   `~/.local/state/aether/scheme.json`.
2. Copies `~/.face.icon` and `~/.face` into `assets/`.
3. Copies the current wallpaper (or video) from `~/.local/state/aether/wallpaper/current` into
   `assets/background`, preserving the video extension.
4. Clears `/var/lib/sddm/.cache/sddm-greeter-qt6` so the next greeter start re-reads the theme.

The `.face*` copies are made because the SDDM greeter runs as the `sddm` user and cannot read a
private home directory.

## Files

- `Main.qml`, `components/`, `singletons/`, `components/shapes/` — theme code.
- `theme.conf` — defaults until the first sync; overwritten by sync.
- `theme.conf.template` — UI defaults with color placeholders.
- `scripts/sync.sh` — Aether state -> SDDM theme sync.
- `metadata.desktop`, `aether-sddm.qmlproject` — theme metadata.

The font is not duplicated here: `tools/install-sddm-theme.sh` copies Google Sans Flex from the
checkout's `assets/google-sans-flex/` into the installed theme.
