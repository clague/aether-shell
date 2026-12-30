import colorsys
import re
from pathlib import Path

from aether_cli.utils.paths import (
    atomic_write,
    atomic_write_user,
    c_state_dir,
    config_dir,
    get_config,
)

THEME_NAME = "Aether"
_HEX6_RE = re.compile(r"#[0-9a-fA-F]{6}\b")
_HEX_ALPHA_RE = re.compile(r"^#[0-9a-fA-F]{6}([0-9a-fA-F]{2})$")
_FOCUS_ACCENT_SECTIONS = frozenset(
    {"ItemView", "PanelButtonCommand", "HeaderSection", "Toolbar", "ToolbarButton"}
)
_SYSTEM_KVANTUM_DIR = Path("/usr/share/Kvantum")


def _clamp(value: float, lo: float = 0.0, hi: float = 1.0) -> float:
    return max(lo, min(hi, value))


def _hex_to_rgb(hex_color: str) -> tuple[float, float, float]:
    h = hex_color.lstrip("#")[:6]
    return int(h[0:2], 16) / 255.0, int(h[2:4], 16) / 255.0, int(h[4:6], 16) / 255.0


def _rgb_to_hex(r: float, g: float, b: float) -> str:
    ri = int(round(_clamp(r) * 255))
    gi = int(round(_clamp(g) * 255))
    bi = int(round(_clamp(b) * 255))
    return f"#{ri:02x}{gi:02x}{bi:02x}"


def _hex_to_hls(hex_color: str) -> tuple[float, float, float]:
    return colorsys.rgb_to_hls(*_hex_to_rgb(hex_color))


def _hls_to_hex(h: float, l: float, s: float) -> str:
    return _rgb_to_hex(*colorsys.hls_to_rgb(h % 1.0, _clamp(l), _clamp(s)))


def _hue_dist(a: float, b: float) -> float:
    d = abs(a - b) % 1.0
    return min(d, 1.0 - d)


def _lerp_rgb(c1: str, c2: str, t: float) -> str:
    t = _clamp(t)
    r1, g1, b1 = _hex_to_rgb(c1)
    r2, g2, b2 = _hex_to_rgb(c2)
    return _rgb_to_hex(r1 + (r2 - r1) * t, g1 + (g2 - g1) * t, b1 + (b2 - b1) * t)


def _sample_ramp(stops: list[str], t: float) -> str:
    if len(stops) == 1:
        return f"#{stops[0].lstrip('#')[:6].lower()}"
    t = _clamp(t)
    scaled = t * (len(stops) - 1)
    idx = min(int(scaled), len(stops) - 2)
    frac = scaled - idx
    return _lerp_rgb(stops[idx], stops[idx + 1], frac)


def _parse_kvconfig_theme(text: str) -> str:
    section = ""
    unsectioned = ""
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", ";")):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1].strip()
            continue
        if "=" not in line:
            continue
        key, value = line.split("=", 1)
        if key.strip() != "theme":
            continue
        val = value.strip().strip('"')
        if section == "General":
            return val
        if not section and not unsectioned:
            unsectioned = val
    return unsectioned


def _update_kvconfig_theme(text: str, new_theme: str) -> str:
    lines = text.splitlines(keepends=True)
    section = ""
    general_idx: int | None = None
    updated = False
    out: list[str] = []

    for raw in lines:
        stripped = raw.strip()
        newline = "\r\n" if raw.endswith("\r\n") else ("\n" if raw.endswith("\n") else "")
        if stripped.startswith("[") and stripped.endswith("]"):
            if section == "General" and not updated:
                out.append(f"theme={new_theme}\n")
                updated = True
            section = stripped[1:-1].strip()
            if section == "General":
                general_idx = len(out)
            out.append(raw)
            continue

        if (
            not updated
            and section == "General"
            and "=" in stripped
            and not stripped.startswith(("#", ";"))
        ):
            key = stripped.split("=", 1)[0].strip()
            if key == "theme":
                out.append(f"theme={new_theme}{newline}")
                updated = True
                continue
        out.append(raw)

    if not updated:
        if section == "General":
            if out and not out[-1].endswith("\n"):
                out[-1] += "\n"
            out.append(f"theme={new_theme}\n")
        elif general_idx is None:
            if out and not out[-1].endswith("\n"):
                out[-1] += "\n"
            out.append(f"[General]\ntheme={new_theme}\n")
        else:
            out.insert(general_idx + 1, f"theme={new_theme}\n")

    return "".join(out)


def _resolve_theme_dir(name: str) -> Path | None:
    if not name:
        return None
    for root in (config_dir / "Kvantum", _SYSTEM_KVANTUM_DIR):
        candidate = root / name
        if (candidate / f"{name}.kvconfig").is_file():
            return candidate
    return None


def _resolve_base_theme(active: str) -> tuple[str, Path] | None:
    base_state = c_state_dir / "kvantum-base.txt"
    cfg_base = str(get_config().get("theme", {}).get("kvantumBase") or "").strip()
    if cfg_base and cfg_base.lower() != THEME_NAME.lower():
        if theme_dir := _resolve_theme_dir(cfg_base):
            return cfg_base, theme_dir

    if active and active.lower() != THEME_NAME.lower():
        if theme_dir := _resolve_theme_dir(active):
            atomic_write(base_state, active)
            return active, theme_dir
        return None

    try:
        saved = base_state.read_text().strip()
    except OSError:
        return None
    if saved and saved.lower() != THEME_NAME.lower():
        if theme_dir := _resolve_theme_dir(saved):
            return saved, theme_dir
    return None


def _col(colours: dict[str, str], *keys: str, fallback: str = "000000") -> str:
    for key in keys:
        val = colours.get(key)
        if isinstance(val, str) and len(val.lstrip("#")) >= 6:
            return f"#{val.lstrip('#')[:6].lower()}"
    return f"#{fallback.lstrip('#')[:6].lower()}"


def _extract_general_colors(text: str) -> dict[str, str]:
    found: dict[str, str] = {}
    section = ""
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", ";")):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1].strip()
            continue
        if section != "GeneralColors" or "=" not in line:
            continue
        key, value = line.split("=", 1)
        val = value.strip()
        if m := _HEX6_RE.match(val):
            found[key.strip()] = m.group(0).lower()
    return found


def _recolor_kvconfig(
    text: str, colours: dict[str, str], mode: str
) -> tuple[str, dict[str, str]]:
    is_dark = mode != "light"
    src_colors = _extract_general_colors(text)

    surface = _col(colours, "surface", "background")
    on_surface = _col(colours, "onSurface", "onBackground", fallback="ffffff" if is_dark else "000000")
    on_surface_variant = _col(colours, "onSurfaceVariant", fallback=on_surface)
    outline = _col(colours, "outline", fallback=on_surface_variant)
    outline_variant = _col(colours, "outlineVariant", fallback=outline)
    primary = _col(colours, "primary", fallback="88c0d0")
    primary_container = _col(colours, "primaryContainer", fallback=primary)
    on_primary_container = _col(colours, "onPrimaryContainer", fallback=on_surface)
    secondary_container = _col(
        colours, "secondaryContainer", fallback=primary_container
    )
    tertiary = _col(colours, "tertiary", "secondary", "primary", fallback=primary)

    general_map = {
        "window.color": surface,
        "base.color": _col(colours, "surfaceContainerLow", fallback=surface),
        "alt.base.color": _col(colours, "surfaceContainer", fallback=surface),
        "button.color": _col(colours, "surfaceContainerHigh", fallback=surface),
        "light.color": _col(colours, "surfaceContainerHighest", fallback=outline_variant),
        "mid.light.color": _col(colours, "surfaceContainerHigh", fallback=surface),
        "dark.color": _col(colours, "surfaceContainerLowest", fallback=surface) if is_dark else outline_variant,
        "mid.color": outline_variant,
        # Kvantum paints selected ItemView/menu fills from its translucent container SVG
        # gradients, so Highlight/HighlightedText must use the matching container pair
        # instead of bright primary + dark onPrimary (which turns dark-on-dark in Qt lists).
        "highlight.color": primary_container,
        "inactive.highlight.color": secondary_container,
        "text.color": on_surface,
        "window.text.color": on_surface,
        "button.text.color": on_surface,
        "disabled.text.color": outline,
        "tooltip.text.color": on_surface,
        "highlight.text.color": on_primary_container,
        "link.color": primary,
        "link.visited.color": tertiary,
        "progress.indicator.text.color": on_surface,
    }

    section = ""
    out: list[str] = []
    for raw in text.splitlines(keepends=True):
        stripped = raw.strip()
        newline = "\r\n" if raw.endswith("\r\n") else ("\n" if raw.endswith("\n") else "")
        if stripped.startswith("[") and stripped.endswith("]"):
            section = stripped[1:-1].strip()
            out.append(raw)
            continue

        if not stripped or stripped.startswith(("#", ";")) or "=" not in stripped:
            out.append(raw)
            continue

        key, value = stripped.split("=", 1)
        k = key.strip()
        v = value.strip()

        if section == "GeneralColors" and k in general_map:
            out.append(f"{k}={general_map[k]}{newline}")
            continue

        if section != "GeneralColors" and k.startswith("text.") and k.endswith(".color"):
            alpha_match = _HEX_ALPHA_RE.match(v)
            alpha = alpha_match.group(1) if alpha_match else ""
            if "disabled" in k:
                target = outline
            elif "toggle" in k or "press" in k:
                target = on_primary_container
            elif "focus" in k:
                target = on_primary_container if section in _FOCUS_ACCENT_SECTIONS else on_surface
            elif "inactive" in k:
                target = on_surface_variant
            else:
                target = on_surface
            out.append(f"{k}={target}{alpha}{newline}")
            continue

        out.append(raw)

    return "".join(out), src_colors


def _recolor_svg(
    text: str,
    colours: dict[str, str],
    src_colors: dict[str, str],
    mode: str,
) -> str:
    is_dark = mode != "light"
    src_window = src_colors.get("window.color", "#1c202f")
    src_highlight = src_colors.get("highlight.color", "#008080")
    win_h, win_l, _win_s = _hex_to_hls(src_window)
    hi_h, hi_l, _hi_s = _hex_to_hls(src_highlight)
    src_dark = win_l < 0.5

    surface = _col(colours, "surface", "background")
    on_surface = _col(colours, "onSurface", "onBackground", fallback="ffffff" if is_dark else "000000")
    on_surface_variant = _col(colours, "onSurfaceVariant", fallback=on_surface)
    outline = _col(colours, "outline", fallback=on_surface_variant)
    outline_variant = _col(colours, "outlineVariant", fallback=outline)
    primary = _col(colours, "primary", fallback="88c0d0")
    primary_container = _col(colours, "primaryContainer", fallback=primary)
    secondary = _col(colours, "secondary", fallback=primary)
    secondary_container = _col(colours, "secondaryContainer", fallback=primary_container)
    error_col = _col(colours, "error", fallback="f38ba8")

    neutral_ramp = [
        _col(colours, "surfaceContainerLowest", fallback=surface),
        surface,
        _col(colours, "surfaceContainerLow", fallback=surface),
        _col(colours, "surfaceContainer", fallback=surface),
        _col(colours, "surfaceContainerHigh", fallback=surface),
        _col(colours, "surfaceContainerHighest", fallback=outline_variant),
        outline_variant,
        outline,
    ]

    pri_h, pri_l, pri_s = _hex_to_hls(primary)
    pri_c_h, pri_c_l, pri_c_s = _hex_to_hls(primary_container)
    _sec_h, _sec_l, sec_s = _hex_to_hls(secondary)
    sec_c_h, sec_c_l, sec_c_s = _hex_to_hls(secondary_container)
    err_h, _err_l, err_s = _hex_to_hls(error_col)

    cache: dict[str, str] = {}

    def map_hex(match: re.Match[str]) -> str:
        raw = match.group(0).lower()
        if raw in cache:
            return cache[raw]

        h, l, s = _hex_to_hls(raw)

        # Pure shadows and specular highlights stay untouched.
        if s < 0.05 and l < 0.04:
            result = "#000000"
        elif s < 0.05 and l > 0.97:
            result = "#ffffff"
        # Neutral foreground text/icons.
        elif s <= 0.38 and ((src_dark and l >= 0.70) or (not src_dark and l <= 0.30)):
            if src_dark:
                blend = _clamp((0.90 - l) / 0.25)
            else:
                blend = _clamp((l - 0.10) / 0.25)
            result = _lerp_rgb(on_surface, on_surface_variant, blend * 0.45)
        # Neutral surfaces, borders, and muted chrome.
        elif s <= 0.30 or (
            s <= 0.35
            and _hue_dist(h, win_h) <= 35.0 / 360.0
            and ((src_dark and l < 0.50) or (not src_dark and l > 0.50))
        ):
            if src_dark:
                if l <= win_l:
                    t = (1.0 / 7.0) * _clamp((l - 0.04) / max(0.01, win_l - 0.04))
                else:
                    t = (1.0 / 7.0) + (6.0 / 7.0) * _clamp(
                        (l - win_l) / max(0.05, 0.48 - win_l)
                    )
            else:
                if l >= win_l:
                    t = (1.0 / 7.0) * _clamp((0.96 - l) / max(0.01, 0.96 - win_l))
                else:
                    t = (1.0 / 7.0) + (6.0 / 7.0) * _clamp(
                        (win_l - l) / max(0.05, win_l - 0.52)
                    )
            result = _sample_ramp(neutral_ramp, t)
        # Semantic red / error indicators.
        elif s > 0.38 and _hue_dist(h, 0.0) <= 20.0 / 360.0:
            result = _hls_to_hex(err_h, _clamp(l, 0.25, 0.75), err_s)
        # Primary accent cluster centered on the base theme's highlight color.
        elif _hue_dist(h, hi_h) <= 45.0 / 360.0:
            if l <= hi_l + 0.15:
                new_l = _clamp(pri_c_l + (l - hi_l) * 0.55, 0.16, 0.84)
                new_s = max(pri_c_s, pri_s * 0.75)
                result = _hls_to_hex(pri_c_h, new_l, new_s)
            else:
                new_l = _clamp(pri_l + (l - 0.55) * 0.30, 0.25, 0.90)
                result = _hls_to_hex(pri_h, new_l, pri_s)
        # Secondary / gradient accent cluster.
        elif l >= 0.58:
            new_l = _clamp(pri_l + (l - 0.65) * 0.35, 0.28, 0.88)
            result = _hls_to_hex(pri_h, new_l, pri_s)
        else:
            new_l = _clamp(sec_c_l + (l - 0.35) * 0.55, 0.14, 0.82)
            new_s = max(sec_c_s, sec_s * 0.65)
            result = _hls_to_hex(sec_c_h, new_l, new_s)

        cache[raw] = result
        return result

    return _HEX6_RE.sub(map_hex, text)


def get_kvantum_window_opacity() -> float | None:
    kv_conf = config_dir / "Kvantum" / "kvantum.kvconfig"
    if not kv_conf.is_file():
        return None
    try:
        active = _parse_kvconfig_theme(kv_conf.read_text())
    except OSError:
        return None
    theme_dir = _resolve_theme_dir(active)
    if theme_dir is None:
        return None
    theme_kv = theme_dir / f"{active}.kvconfig"
    try:
        text = theme_kv.read_text()
    except OSError:
        return None

    translucent = False
    reduce_opacity = 0.0
    section = ""
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith(("#", ";")):
            continue
        if line.startswith("[") and line.endswith("]"):
            section = line[1:-1].strip()
            continue
        if section != "%General" or "=" not in line:
            continue
        key, value = line.split("=", 1)
        k = key.strip()
        v = value.strip()
        if k == "translucent_windows":
            translucent = v.lower() == "true"
        elif k == "reduce_window_opacity":
            try:
                reduce_opacity = float(v)
            except ValueError:
                pass

    if translucent and reduce_opacity > 0:
        return round(_clamp((100.0 - reduce_opacity) / 100.0), 4)
    return None


def apply_kvantum(colours: dict[str, str], mode: str) -> None:
    kv_conf = config_dir / "Kvantum" / "kvantum.kvconfig"
    if not kv_conf.is_file():
        return

    conf_text = kv_conf.read_text()
    active = _parse_kvconfig_theme(conf_text)
    resolved = _resolve_base_theme(active)
    if resolved is None:
        return

    base_name, base_dir = resolved
    src_kv = (base_dir / f"{base_name}.kvconfig").read_text()
    dst_kv, src_colors = _recolor_kvconfig(src_kv, colours, mode)

    out_dir = config_dir / "Kvantum" / THEME_NAME
    atomic_write(out_dir / f"{THEME_NAME}.kvconfig", dst_kv)

    src_svg_path = base_dir / f"{base_name}.svg"
    if src_svg_path.is_file():
        dst_svg = _recolor_svg(src_svg_path.read_text(), colours, src_colors, mode)
        atomic_write(out_dir / f"{THEME_NAME}.svg", dst_svg)

    updated_conf = _update_kvconfig_theme(conf_text, THEME_NAME)
    if updated_conf != conf_text:
        atomic_write_user(kv_conf, updated_conf)
