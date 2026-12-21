#!/usr/bin/env bash
# Publish Aether's scheme, wallpaper and avatar to the SDDM theme.
#
# Runs as root (the greeter cannot read the user's home). Aether's CLI calls it through
# cli.json's theme.postHook / wallpaper.postHook, and `tools/install-sddm-theme.sh` runs it
# once at install time. --posthook is accepted for compatibility and behaves like a normal run.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "$0")" && pwd)"
THEME_DIR="$(cd -- "$SCRIPT_DIR/.." && pwd)"

user_path_exists() {
    sudo -H -u "$REAL_USER" test -e "$1" || sudo -H -u "$REAL_USER" test -L "$1"
}

# Ensure we don't copy invalid files,
# or anything the user shouldn't have access to.
copy_user_file() {
    local src="$1"
    local dest="$2"
    local max_bytes="$3"

    local dest_dir base read_tmp dest_tmp actual_size
    dest_dir="$(dirname -- "$dest")"
    base="$(basename -- "$dest")"

    install -d -o root -g root -m 0755 "$dest_dir"

    read_tmp="$(mktemp)"
    dest_tmp="$(mktemp "$dest_dir/.${base}.tmp.XXXXXX")"

    fail_cleanup() {
        rm -f -- "$read_tmp" "$dest_tmp"
        return 1
    }

    if ! sudo -H -u "$REAL_USER" test -f "$src" || \
        ! sudo -H -u "$REAL_USER" test -r "$src"; then
        fail_cleanup
        return
    fi

    if ! sudo -H -u "$REAL_USER" head -c "$((max_bytes + 1))" -- "$src" | cat > "$read_tmp"; then
        fail_cleanup
        return
    fi

    actual_size="$(stat -c '%s' "$read_tmp")"

    if [ "$actual_size" -gt "$max_bytes" ]; then
        echo "WARNING: Skipping oversized file: $src" >&2
        fail_cleanup
        return
    fi

    if ! install -o root -g root -m 0644 "$read_tmp" "$dest_tmp"; then
        fail_cleanup
        return
    fi

    if ! mv -f -- "$dest_tmp" "$dest"; then
        fail_cleanup
        return
    fi

    rm -f -- "$read_tmp"
    return 0
}

sync_optional_user_file() {
    local src="$1"
    local dest="$2"
    local max_bytes="$3"
    local label="$4"

    if copy_user_file "$src" "$dest" "$max_bytes"; then
        echo "✓ Synced $label"
    else
        rm -f -- "$dest"

        if user_path_exists "$src"; then
            echo "WARNING: Skipping unreadable or invalid $label: $src" >&2
        fi
    fi
}

# Read a user file into a temp file as that user, enforcing a size cap.
read_user_file() {
    local src="$1"
    local dest="$2"
    local max_bytes="$3"

    sudo -H -u "$REAL_USER" test -f "$src" || return 1
    sudo -H -u "$REAL_USER" test -r "$src" || return 1
    sudo -H -u "$REAL_USER" head -c "$((max_bytes + 1))" -- "$src" > "$dest" || return 1
    [ "$(stat -c '%s' "$dest")" -le "$max_bytes" ]
}

render_with_template() {
    local template="$1"
    local scheme_tmp="$2"
    local out_tmp="$3"

    python3 - "$template" "$scheme_tmp" "$out_tmp" <<'PY'
import json
import re
import sys

template_path, scheme_path, out_path = sys.argv[1:4]
with open(scheme_path, encoding="utf-8") as f:
    scheme = json.load(f)
colours = scheme.get("colours")
if not isinstance(colours, dict):
    raise SystemExit("scheme.json has no colours object")

def fill(match):
    field = match.group(1).strip()
    if field == "mode":
        return str(scheme.get("mode", "dark"))
    name, _, form = field.partition(".")
    value = colours.get(name)
    if not isinstance(value, str) or not re.fullmatch(r"[0-9a-fA-F]{6}", value):
        return match.group(0)
    if form == "hex":
        return value
    return match.group(0)

with open(template_path, encoding="utf-8") as f:
    rendered = re.sub(r"\{\{\s*([\w.]+)\s*\}\}", fill, f.read())
leftover = re.findall(r"\{\{[^}]*\}\}", rendered)
if leftover:
    raise SystemExit(f"unresolved placeholders: {leftover[:3]}")
with open(out_path, "w", encoding="utf-8") as f:
    f.write(rendered)
PY
}

render_theme_conf() {
    local default_template="$THEME_DIR/theme.conf.template"
    local template="$default_template"
    local user_template="$REAL_HOME/.config/aether/templates/sddm-theme.conf"
    local scheme_file="$AETHER_STATE/scheme.json"
    local max_bytes=$((1024 * 1024))
    local template_tmp scheme_tmp out_tmp

    template_tmp="$(mktemp)"
    scheme_tmp="$(mktemp)"
    out_tmp="$(mktemp)"

    if read_user_file "$user_template" "$template_tmp" "$max_bytes"; then
        template="$template_tmp"
    fi

    if ! read_user_file "$scheme_file" "$scheme_tmp" "$max_bytes"; then
        rm -f -- "$template_tmp" "$scheme_tmp" "$out_tmp"
        echo "No readable Aether scheme found, leaving existing theme.conf unchanged."
        return 0
    fi

    if ! render_with_template "$template" "$scheme_tmp" "$out_tmp"; then
        if [ "$template" = "$default_template" ] || \
            ! render_with_template "$default_template" "$scheme_tmp" "$out_tmp"; then
            rm -f -- "$template_tmp" "$scheme_tmp" "$out_tmp"
            echo "WARNING: Could not render Aether scheme into theme.conf" >&2
            return 1
        fi
        echo "WARNING: user sddm-theme.conf could not be rendered, using theme default" >&2
    fi

    install -o root -g root -m 0644 "$out_tmp" "$THEME_DIR/theme.conf"
    rm -f -- "$template_tmp" "$scheme_tmp" "$out_tmp"
    echo "✓ Synced theme.conf"
}

# Get the real user and home directory
if [ -n "${SUDO_USER:-}" ]; then
    REAL_USER="$SUDO_USER"
else
    echo "ERROR: Cannot determine target user. Try running with sudo." >&2
    exit 1
fi

REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
if [ -z "$REAL_HOME" ] || [ "$REAL_HOME" = "/" ]; then
    echo "ERROR: Could not determine a valid home directory for $REAL_USER." >&2
    exit 1
fi

AETHER_STATE="$REAL_HOME/.local/state/aether"

# Clear SDDM greeter QML cache so the next greeter start reads the new assets.
rm -rf /var/lib/sddm/.cache/sddm-greeter-qt6

# 1. Sync theme.conf from the current Aether scheme.
render_theme_conf

# 2. Sync avatar files into theme assets so sddm can safely access them without permission issues.
sync_optional_user_file \
    "$REAL_HOME/.face.icon" \
    "$THEME_DIR/assets/avatar.face.icon" \
    "$((5 * 1024 * 1024))" \
    "avatar.face.icon"

sync_optional_user_file \
    "$REAL_HOME/.face" \
    "$THEME_DIR/assets/avatar.face" \
    "$((5 * 1024 * 1024))" \
    "avatar.face"

# 3. Sync Wallpaper LAST
WALLPAPER_SRC="$AETHER_STATE/wallpaper/current"
MAX_WALLPAPER_BYTES=$((50 * 1024 * 1024))
MAX_VIDEO_WALLPAPER_BYTES=$((250 * 1024 * 1024))
WALLPAPER_DEST="$THEME_DIR/assets/background"

# Video wallpapers are synced with a proper extension (needed for SDDM to recognize it)
if command -v file >/dev/null 2>&1; then
    WALLPAPER_MIME="$(sudo -H -u "$REAL_USER" file -b --mime-type -L "$WALLPAPER_SRC" 2>/dev/null || true)"
    case "$WALLPAPER_MIME" in
        video/*)
            WALLPAPER_EXT=""
            case "$WALLPAPER_MIME" in
                video/webm) WALLPAPER_EXT="webm" ;;
                video/x-matroska) WALLPAPER_EXT="mkv" ;;
                video/quicktime) WALLPAPER_EXT="mov" ;;
                video/x-msvideo) WALLPAPER_EXT="avi" ;;
            esac
            if [ -z "$WALLPAPER_EXT" ]; then
                WALLPAPER_TARGET="$(sudo -H -u "$REAL_USER" readlink -f "$WALLPAPER_SRC" 2>/dev/null || true)"
                TARGET_EXT="$(printf '%s' "${WALLPAPER_TARGET##*.}" | tr '[:upper:]' '[:lower:]')"
                case "$TARGET_EXT" in
                    mp4|m4v|webm|mkv|mov|avi) WALLPAPER_EXT="$TARGET_EXT" ;;
                    *) WALLPAPER_EXT="mp4" ;;
                esac
            fi
            WALLPAPER_DEST="$THEME_DIR/assets/background.$WALLPAPER_EXT"
            ;;
    esac
fi

MAX_BYTES="$MAX_WALLPAPER_BYTES"
case "$WALLPAPER_DEST" in
    *.mp4|*.m4v|*.webm|*.mkv|*.mov|*.avi) MAX_BYTES="$MAX_VIDEO_WALLPAPER_BYTES" ;;
esac

if copy_user_file "$WALLPAPER_SRC" "$WALLPAPER_DEST" "$MAX_BYTES"; then
    # make sure to remove stale wallpapers
    # copy first then remove old
    for old in "$THEME_DIR/assets/background" "$THEME_DIR/assets/background."*; do
        if [ -e "$old" ] && [ "$old" != "$WALLPAPER_DEST" ]; then
            rm -f -- "$old"
        fi
    done
    echo "✓ Synced background"
else
    echo "No readable wallpaper found, leaving existing background unchanged."
fi
