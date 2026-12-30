import fcntl
import json
import os
import re
import shutil
import subprocess
import tempfile
import time
from pathlib import Path

from aether_cli.utils.colour import get_dynamic_colours
from aether_cli.utils.io import error, failures, log_exception, reset_failures, warn
from aether_cli.utils.kvantum import apply_kvantum as _apply_kvantum
from aether_cli.utils.kvantum import get_kvantum_window_opacity
from aether_cli.utils.paths import (
    atomic_write,
    atomic_write_user,
    c_state_dir,
    config_dir,
    data_dir,
    get_config,
    hypr_scheme_path,
    templates_dir,
    theme_dir,
    user_templates_dir,
)
from aether_cli.utils.scheme import get_scheme


def gen_lua(colours: dict[str, str]) -> str:
    lua = "return {\n"
    for name, colour in colours.items():
        lua += f'  {name} = "{colour}",\n'
    lua += "}"
    return lua


def gen_scss(colours: dict[str, str]) -> str:
    scss = ""
    for name, colour in colours.items():
        scss += f"${name}: #{colour};\n"
    return scss


def gen_replace(colours: dict[str, str], template: Path, hash: bool = False) -> str:
    new_template = template.read_text()
    for name, colour in colours.items():
        new_template = new_template.replace(
            f"{{{{ ${name} }}}}", f"#{colour}" if hash else colour
        )
    return new_template


def gen_replace_dynamic(colours: dict[str, str], template: Path, mode: str) -> str:
    def fill_colour(match: re.Match) -> str:
        data = match.group(1).strip().split(".")
        if len(data) != 2:
            return match.group()
        col, form = data
        if col not in colours_dyn or not hasattr(colours_dyn[col], form):
            return match.group()
        return str(getattr(colours_dyn[col], form))

    # match atomic {{ . }} pairs
    dotField = r"\{\{((?:(?!\{\{|\}\}).)*)\}\}"

    # match {{ mode }}
    modeField = r"\{\{\s*mode\s*\}\}"

    colours_dyn = get_dynamic_colours(colours)
    template_content = template.read_text()

    template_filled = re.sub(dotField, fill_colour, template_content)
    template_filled = re.sub(modeField, mode, template_filled)

    return template_filled


def hex_to_ansi(c: str, *i: int) -> str:
    """Hex to ANSI sequence (e.g. ffffff, 11 -> \x1b]11;rgb:ff/ff/ff\x1b\\)"""
    return f"\x1b]{';'.join(map(str, i))};rgb:{c[0:2]}/{c[2:4]}/{c[4:6]}\x1b\\"


def gen_sequences(colours: dict[str, str]) -> str:
    """
    10: foreground
    11: background
    12: cursor
    17: selection background
    19: selection foreground
    4:
        0 - 7: normal colours
        8 - 15: bright colours
        16+: 256 colours
    """
    return (
        hex_to_ansi(colours["onSurface"], 10)
        + hex_to_ansi(colours["surface"], 11)
        + hex_to_ansi(colours["secondary"], 12)
        + hex_to_ansi(colours["secondary"], 17)
        + hex_to_ansi(colours["onSecondary"], 19)
        + hex_to_ansi(colours["term0"], 4, 0)
        + hex_to_ansi(colours["term1"], 4, 1)
        + hex_to_ansi(colours["term2"], 4, 2)
        + hex_to_ansi(colours["term3"], 4, 3)
        + hex_to_ansi(colours["term4"], 4, 4)
        + hex_to_ansi(colours["term5"], 4, 5)
        + hex_to_ansi(colours["term6"], 4, 6)
        + hex_to_ansi(colours["term7"], 4, 7)
        + hex_to_ansi(colours["term8"], 4, 8)
        + hex_to_ansi(colours["term9"], 4, 9)
        + hex_to_ansi(colours["term10"], 4, 10)
        + hex_to_ansi(colours["term11"], 4, 11)
        + hex_to_ansi(colours["term12"], 4, 12)
        + hex_to_ansi(colours["term13"], 4, 13)
        + hex_to_ansi(colours["term14"], 4, 14)
        + hex_to_ansi(colours["term15"], 4, 15)
        + hex_to_ansi(colours["primary"], 4, 16)
        + hex_to_ansi(colours["secondary"], 4, 17)
        + hex_to_ansi(colours["tertiary"], 4, 18)
    )


SHELLS = {
    "sh",
    "bash",
    "zsh",
    "fish",
    "dash",
    "ksh",
    "mksh",
    "nu",
    "elvish",
    "xonsh",
    "csh",
    "tcsh",
}


def _comm(pid: int) -> str:
    try:
        return Path(f"/proc/{pid}/comm").read_text().strip()
    except OSError:
        return ""


def _foreground_shell(fd: int) -> bool:
    try:
        return _comm(os.tcgetpgrp(fd)) in SHELLS
    except OSError:
        return False


@log_exception
def apply_terms(sequences: str) -> None:
    state = c_state_dir / "sequences.txt"
    atomic_write(state, sequences)

    try:
        own_tty = os.ttyname(0)
    except OSError:
        own_tty = ""

    # The palette belongs in shell sessions. Writing it into a TUI's pty makes that program read
    # the OSC sequence as input; OpenCode turned it into a desktop notification. `own_tty` is the
    # terminal the command was typed into, where the foreground process is the CLI instead of the
    # shell; only include it when a shell is the parent.
    own_is_shell = bool(own_tty) and _comm(os.getppid()) in SHELLS

    pts_path = Path("/dev/pts")
    for pt in pts_path.iterdir():
        if not pt.name.isdigit():
            continue
        try:
            # Use non-blocking write with timeout to prevent hangs
            fd = os.open(str(pt), os.O_WRONLY | os.O_NONBLOCK | os.O_NOCTTY)
        except (PermissionError, OSError, BlockingIOError):
            # Skip terminals that are busy, closed, or inaccessible
            continue
        try:
            if not ((str(pt) == own_tty and own_is_shell) or _foreground_shell(fd)):
                continue
            os.write(fd, sequences.encode())
        except (PermissionError, OSError, BlockingIOError):
            pass
        finally:
            os.close(fd)


# The options hypr/variables.lua derives from the scheme. Hyprland reads those variables when
# it loads the config, so writing scheme.current changes nothing on screen until a reload -- and
# a full `hyprctl reload` re-runs every `exec_cmd` in the config (a second cliphist watcher, a
# second mpris-proxy). Setting the options directly is what makes a new scheme visible now.
# Keep the suffixes in step with hypr/variables.lua; the alpha of each is its own decision.
_HYPR_SCHEME_OPTIONS = (
    ("general:col.active_border", "primary", "e6"),
    ("general:col.inactive_border", "onSurfaceVariant", "11"),
    ("group:col.border_active", "primary", "e6"),
    ("group:col.border_inactive", "onSurfaceVariant", "11"),
    ("group:col.border_locked_active", "primary", "e6"),
    ("group:col.border_locked_inactive", "onSurfaceVariant", "11"),
    ("group:groupbar:col.active", "primary", "d4"),
    ("group:groupbar:col.inactive", "outline", "d4"),
    ("group:groupbar:col.locked_active", "primary", "d4"),
    ("group:groupbar:col.locked_inactive", "secondary", "d4"),
    ("group:groupbar:text_color", "onPrimary", ""),
    ("misc:background_color", "surfaceContainer", ""),
    ("decoration:shadow:color", "inversePrimary", "10"),
)


@log_exception
def apply_hypr(colours: dict[str, str]) -> None:
    # State, not ~/.config/hypr: the compositor's package.path includes the state dir, so the
    # generated colours stay out of the dotfiles (D11). Lua only -- `hyprland.lua` is the only
    # config this tree ships, and a conf-format file here would be a syntax error at login.
    atomic_write(hypr_scheme_path, gen_lua(colours))

    # Outside a session there is nothing to talk to; the file above is all a login needs.
    if not os.environ.get("HYPRLAND_INSTANCE_SIGNATURE"):
        return

    if (config_dir / "hypr" / "hyprland.lua").is_file():
        apply_hypr_lua(colours)
        return

    # hyprlang config: one keyword per option. A Lua config has no `keyword` command at all --
    # it answers "unknown request" -- so the two paths cannot be merged.
    for option, name, alpha in _HYPR_SCHEME_OPTIONS:
        colour = colours.get(name)
        if not colour:
            continue
        value = f"rgba({colour}{alpha})" if alpha else f"rgb({colour})"
        subprocess.run(
            ["hyprctl", "keyword", option, value],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )


def apply_hypr_lua(colours: dict[str, str]) -> None:
    """Push the scheme's options into a running Lua-config Hyprland.

    `hl.config` is the same call the config makes at load, so this re-applies exactly the
    values `hypr/variables.lua` derives. One eval, not one process per option.
    """
    try:
        primary = colours["primary"]
        on_surface_variant = colours["onSurfaceVariant"]
        on_primary = colours["onPrimary"]
        outline = colours["outline"]
        secondary = colours["secondary"]
        surface_container = colours["surfaceContainer"]
        inverse_primary = colours["inversePrimary"]
    except KeyError:
        return

    lua = (
        "hl.config({"
        f' general = {{ col = {{ active_border = "rgba({primary}e6)",'
        f' inactive_border = "rgba({on_surface_variant}11)" }} }},'
        f' group = {{ col = {{ border_active = "rgba({primary}e6)",'
        f' border_inactive = "rgba({on_surface_variant}11)",'
        f' border_locked_active = "rgba({primary}e6)",'
        f' border_locked_inactive = "rgba({on_surface_variant}11)" }},'
        f' groupbar = {{ text_color = "rgb({on_primary})",'
        f' col = {{ active = "rgba({primary}d4)", inactive = "rgba({outline}d4)",'
        f' locked_active = "rgba({primary}d4)", locked_inactive = "rgba({secondary}d4)" }} }} }},'
        f' misc = {{ background_color = "rgb({surface_container})" }},'
        f' decoration = {{ shadow = {{ color = "rgba({inverse_primary}10)" }} }}'
        " })"
    )
    subprocess.run(
        ["hyprctl", "eval", lua],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
        check=False,
    )


@log_exception
def apply_discord(scss: str) -> None:
    with tempfile.TemporaryDirectory("w") as tmp_dir:
        (Path(tmp_dir) / "_colours.scss").write_text(scss)
        conf = subprocess.check_output(
            ["sass", "-I", tmp_dir, templates_dir / "discord.scss"], text=True
        )

    for client in (
        "Equicord",
        "Vencord",
        "BetterDiscord",
        "equibop",
        "vesktop",
        "legcord",
    ):
        atomic_write(config_dir / client / "themes/caelestia.theme.css", conf)


@log_exception
def apply_pandora(colours: dict[str, str], mode: str) -> None:
    template = gen_replace(colours, templates_dir / "pandora.json", hash=True)
    template = template.replace("{{ $mode }}", mode)
    atomic_write(data_dir / "PandoraLauncher/themes/caelestia.json", template)


@log_exception
def apply_spicetify(colours: dict[str, str], mode: str) -> None:
    template = gen_replace(colours, templates_dir / f"spicetify-{mode}.ini")
    atomic_write(config_dir / "spicetify/Themes/caelestia/color.ini", template)


@log_exception
def apply_fuzzel(colours: dict[str, str]) -> None:
    template = gen_replace(colours, templates_dir / "fuzzel.ini")
    atomic_write_user(config_dir / "fuzzel/fuzzel.ini", template)


@log_exception
def apply_btop(colours: dict[str, str]) -> None:
    template = gen_replace(colours, templates_dir / "btop.theme", hash=True)
    atomic_write(config_dir / "btop/themes/caelestia.theme", template)
    subprocess.run(["killall", "-USR2", "btop"], stderr=subprocess.DEVNULL)


@log_exception
def apply_nvtop(colours: dict[str, str]) -> None:
    template = gen_replace(colours, templates_dir / "nvtop.colors", hash=True)
    atomic_write(config_dir / "nvtop/nvtop.colors", template)


@log_exception
def apply_htop(colours: dict[str, str]) -> None:
    template = gen_replace(colours, templates_dir / "htop.theme", hash=True)
    atomic_write_user(config_dir / "htop/htoprc", template)
    subprocess.run(["killall", "-USR2", "htop"], stderr=subprocess.DEVNULL)


def sync_papirus_colors(hex_color: str) -> None:
    """Sync Papirus folder icon colors using hue/saturation analysis"""
    try:
        result = subprocess.run(
            ["which", "papirus-folders"], capture_output=True, check=False
        )
        if result.returncode != 0:
            return
    except Exception:
        return

    papirus_paths = [
        Path("/usr/share/icons/Papirus"),
        Path("/usr/share/icons/Papirus-Dark"),
        Path.home() / ".local/share/icons/Papirus",
        Path.home() / ".icons/Papirus",
    ]

    if not any(p.exists() for p in papirus_paths):
        return

    r = int(hex_color[0:2], 16)
    g = int(hex_color[2:4], 16)
    b = int(hex_color[4:6], 16)

    # Brightness and saturation
    max_val = max(r, g, b)
    min_val = min(r, g, b)
    brightness = max_val
    saturation = 0 if max_val == 0 else ((max_val - min_val) * 100) // max_val

    # Low saturation = grayscale
    if saturation < 20:
        if brightness < 85:
            color = "black"
        elif brightness < 170:
            color = "grey"
        else:
            color = "white"
    # Medium-low saturation with high brightness = pale variants
    elif saturation < 60 and brightness > 180:
        use_pale = True
        color = _determine_hue_color(r, g, b, brightness, use_pale)
    else:
        color = _determine_hue_color(r, g, b, brightness, False)

    try:
        subprocess.Popen(
            ["sudo", "-n", "papirus-folders", "-C", color, "-u"],
            stderr=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            start_new_session=True,
        )
    except Exception:
        pass


def _determine_hue_color(
    r: int, g: int, b: int, brightness: int, use_pale: bool
) -> str:
    if b > r and b > g:
        # Blue dominant
        r_ratio = (r * 100) // b if b > 0 else 0
        g_ratio = (g * 100) // b if b > 0 else 0
        rg_diff = abs(r - g)

        if r_ratio > 70 and g_ratio > 70:
            # Both R and G high relative to B = light blue/periwinkle
            if rg_diff < 15:
                return "blue"
            elif r > g:
                return "violet"
            else:
                return "cyan"
        elif r_ratio > 60 and r > g:
            return "violet"
        elif g_ratio > 60 and g > r:
            return "cyan"
        else:
            return "blue"
    elif r > g and r > b:
        # Red dominant
        if g > b + 30:
            # Orange/yellow-ish/brown
            rg_ratio = (g * 100) // r if r > 0 else 0
            if use_pale:
                if rg_ratio > 70 and brightness < 220:
                    return "palebrown"
                else:
                    return "paleorange"
            else:
                if rg_ratio > 70 and brightness < 180:
                    return "brown"
                else:
                    return "orange"
        elif b > g + 20:
            return "pink"
        else:
            return "pink" if use_pale else "red"
    elif g > r and g > b:
        # Green dominant
        if r > b + 30:
            return "yellow"
        else:
            return "green"
    else:
        return "grey"


@log_exception
def apply_gtk(
    colours: dict[str, str], mode: str, icon_theme: str | None = None
) -> None:
    gtk_template = gen_replace(colours, templates_dir / "gtk.css", hash=True)
    thunar_template = gen_replace(colours, templates_dir / "thunar.css", hash=True)

    for gtk_version in ["gtk-3.0", "gtk-4.0"]:
        gtk_config_dir = config_dir / gtk_version
        atomic_write_user(gtk_config_dir / "gtk.css", gtk_template)
        atomic_write_user(gtk_config_dir / "thunar.css", thunar_template)

    subprocess.run(
        ["dconf", "write", "/org/gnome/desktop/interface/gtk-theme", "'adw-gtk3-dark'"]
    )
    subprocess.run(
        [
            "dconf",
            "write",
            "/org/gnome/desktop/interface/color-scheme",
            f"'prefer-{mode}'",
        ]
    )
    gtk_icon_theme = (
        icon_theme if icon_theme is not None else f"Papirus-{mode.capitalize()}"
    )
    subprocess.run(
        [
            "dconf",
            "write",
            "/org/gnome/desktop/interface/icon-theme",
            f"'{gtk_icon_theme}'",
        ]
    )

    sync_papirus_colors(colours["primary"])


def _hex_to_rgb_tuple(hex_color: str) -> tuple[int, int, int]:
    h = hex_color.lstrip("#")[:6]
    return int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)


def _konsole_rgb(hex_color: str) -> str:
    r, g, b = _hex_to_rgb_tuple(hex_color)
    return f"{r},{g},{b}"


def _blend_hex(fg: str, bg: str, ratio: float) -> str:
    r1, g1, b1 = _hex_to_rgb_tuple(fg)
    r2, g2, b2 = _hex_to_rgb_tuple(bg)
    r = int(round(r1 + (r2 - r1) * ratio))
    g = int(round(g1 + (g2 - g1) * ratio))
    b = int(round(b1 + (b2 - b1) * ratio))
    return f"{r:02x}{g:02x}{b:02x}"


def gen_konsole(
    colours: dict[str, str], opacity: str = "1", blur: str = "false"
) -> str:
    bg = colours.get("surface") or colours["background"]
    bg_faint = colours.get("surfaceContainerLow") or bg
    bg_intense = colours.get("surfaceContainer") or bg
    fg = colours.get("onSurface") or colours["onBackground"]
    fg_faint = colours.get("onSurfaceVariant") or fg
    fg_intense = colours.get("primary") or fg

    sections = [
        f"[Background]\nColor={_konsole_rgb(bg)}",
        f"[BackgroundFaint]\nColor={_konsole_rgb(bg_faint)}",
        f"[BackgroundIntense]\nColor={_konsole_rgb(bg_intense)}",
    ]

    for i in range(8):
        normal = colours[f"term{i}"]
        faint = _blend_hex(normal, bg, 0.35)
        intense = colours[f"term{i + 8}"]
        sections.extend(
            [
                f"[Color{i}]\nColor={_konsole_rgb(normal)}",
                f"[Color{i}Faint]\nColor={_konsole_rgb(faint)}",
                f"[Color{i}Intense]\nColor={_konsole_rgb(intense)}",
            ]
        )

    sections.extend(
        [
            f"[Foreground]\nColor={_konsole_rgb(fg)}",
            f"[ForegroundFaint]\nColor={_konsole_rgb(fg_faint)}",
            f"[ForegroundIntense]\nColor={_konsole_rgb(fg_intense)}",
            (
                "[General]\n"
                "Anchor=0.5,0.5\n"
                f"Blur={blur}\n"
                "ColorRandomization=false\n"
                "Description=Aether\n"
                "FillStyle=Tile\n"
                f"Opacity={opacity}\n"
                "Wallpaper=\n"
                "WallpaperFlipType=NoFlip\n"
                "WallpaperOpacity=1"
            ),
        ]
    )

    return "\n\n".join(sections) + "\n"


def _resolve_konsole_prefs() -> tuple[str, str]:
    cfg = get_config().get("theme", {})

    if (explicit_opacity := cfg.get("konsoleOpacity")) is not None:
        try:
            opacity = f"{float(explicit_opacity):g}"
        except (TypeError, ValueError):
            opacity = "1"
    elif (kv_opacity := get_kvantum_window_opacity()) is not None:
        opacity = f"{kv_opacity:g}"
    else:
        opacity = "1"
        shell_cfg = config_dir / "aether/shell.json"
        try:
            shell_data = json.loads(shell_cfg.read_text())
            transparency = shell_data.get("appearance", {}).get("transparency", {})
            if transparency.get("enabled") and isinstance(
                transparency.get("base"), (int, float)
            ):
                opacity = f"{round(float(transparency['base']), 2):g}"
        except (OSError, json.JSONDecodeError, ValueError):
            pass

    if (explicit_blur := cfg.get("konsoleBlur")) is not None:
        blur = "true" if bool(explicit_blur) else "false"
    else:
        blur = "false"

    return opacity, blur


@log_exception
def apply_konsole(colours: dict[str, str]) -> None:
    path = data_dir / "konsole/Aether.colorscheme"
    opacity, blur = _resolve_konsole_prefs()
    atomic_write(path, gen_konsole(colours, opacity=opacity, blur=blur))


@log_exception
def apply_kvantum(colours: dict[str, str], mode: str) -> None:
    _apply_kvantum(colours, mode)


@log_exception
def apply_warp(colours: dict[str, str], mode: str) -> None:
    warp_mode = "darker" if mode == "dark" else "lighter"

    template = gen_replace(colours, templates_dir / "warp.yaml", hash=True)
    template = template.replace("{{ $warp_mode }}", warp_mode)
    atomic_write(data_dir / "warp-terminal/themes/caelestia.yaml", template)


@log_exception
def apply_chromium(colours: dict[str, str]) -> None:
    surface_hex = colours["surface"]
    theme_color = f"#{surface_hex}"
    browsers = [
        ("chromium", Path("/etc/chromium/policies/managed")),
        ("brave", Path("/etc/brave/policies/managed")),
        ("google-chrome-stable", Path("/etc/opt/chrome/policies/managed")),
    ]

    for cmd, policy_dir in browsers:
        if shutil.which(cmd) is None:
            continue
        if not policy_dir.is_dir():
            subprocess.run(
                ["sudo", "-n", "mkdir", "-p", str(policy_dir)],
                stderr=subprocess.DEVNULL,
            )
        if not policy_dir.is_dir():
            warn(f"Unable to create {policy_dir} directory")
            continue

        # Use tee instead of atomic_write cause we need sudo
        subprocess.run(
            ["sudo", "-n", "tee", str(policy_dir / "caelestia.json")],
            input=json.dumps(
                {"BrowserThemeColor": theme_color, "BrowserColorScheme": "device"}
            ),
            text=True,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        subprocess.run(
            [cmd, "--refresh-platform-policy", "--no-startup-window"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )


def apply_zed(colours: dict[str, str], mode: str) -> None:
    theme_path = config_dir / "zed/themes/caelestia.json"
    # Zed's file watcher does not detect changes through symlinks,
    # so resolve to a regular file before writing
    if theme_path.is_symlink():
        theme_path.unlink()

    content = gen_replace_dynamic(colours, templates_dir / "zed.json", mode)
    atomic_write(theme_path, content)


@log_exception
def apply_cava(colours: dict[str, str]) -> None:
    template = gen_replace(colours, templates_dir / "cava.conf", hash=True)
    atomic_write_user(config_dir / "cava/config", template)
    subprocess.run(["killall", "-USR2", "cava"], stderr=subprocess.DEVNULL)


@log_exception
def apply_user_templates(colours: dict[str, str], mode: str) -> None:
    if not user_templates_dir.is_dir():
        return

    for file in user_templates_dir.iterdir():
        if file.is_file():
            content = gen_replace_dynamic(colours, file, mode)
            atomic_write(theme_dir / file.name, content)


def apply_colours(colours: dict[str, str], mode: str) -> bool:
    reset_failures()
    # Use file-based lock to prevent concurrent theme changes
    lock_file = c_state_dir / "theme.lock"
    c_state_dir.mkdir(parents=True, exist_ok=True)

    with open(lock_file, "w") as lock_fd:
        # Wait instead of dropping the change: two quick actions (wallpaper, then mode)
        # used to leave the second one silently unapplied.
        deadline = time.monotonic() + 10
        while True:
            try:
                fcntl.flock(lock_fd.fileno(), fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    error("another theme change is still running; gave up")
                    return False
                time.sleep(0.1)

        cfg = get_config().get("theme", {})

        def check(key: str) -> bool:
            return cfg[key] if key in cfg else True

        if check("enableTerm"):
            apply_terms(gen_sequences(colours))
        if check("enableHypr"):
            apply_hypr(colours)
        if check("enableDiscord"):
            apply_discord(gen_scss(colours))
        if check("enableSpicetify"):
            apply_spicetify(colours, mode)
        if check("enablePandora"):
            apply_pandora(colours, mode)
        if check("enableFuzzel"):
            apply_fuzzel(colours)
        if check("enableBtop"):
            apply_btop(colours)
        if check("enableNvtop"):
            apply_nvtop(colours)
        if check("enableHtop"):
            apply_htop(colours)
        icon_theme = cfg.get(f"iconTheme{mode.capitalize()}") or cfg.get("iconTheme")
        if check("enableGtk"):
            apply_gtk(colours, mode, icon_theme)
        if check("enableKvantum") and check("enableQt"):
            apply_kvantum(colours, mode)
        if check("enableKonsole"):
            apply_konsole(colours)
        if check("enableWarp"):
            apply_warp(colours, mode)
        if check("enableChromium"):
            apply_chromium(colours)
        if check("enableZed"):
            apply_zed(colours, mode)
        if check("enableCava"):
            apply_cava(colours)
        apply_user_templates(colours, mode)

        if failed := failures():
            error(f"{len(failed)} theme target(s) failed: {', '.join(failed)}")
            return False

        if post_hook := cfg.get("postHook"):
            scheme = get_scheme()
            subprocess.run(
                post_hook,
                shell=True,
                env={
                    **os.environ,
                    "SCHEME_NAME": scheme.name,
                    "SCHEME_FLAVOUR": scheme.flavour,
                    "SCHEME_MODE": scheme.mode,
                    "SCHEME_VARIANT": scheme.variant,
                    "SCHEME_COLOURS": json.dumps(scheme.colours),
                },
                stderr=subprocess.DEVNULL,
            )

        return True

        pass
