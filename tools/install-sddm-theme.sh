#!/usr/bin/env bash
# Install the Aether SDDM theme and point Aether's theme/wallpaper hooks at it.
set -euo pipefail

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SRC="$ROOT/packaging/sddm-aether"
FONT_SRC="$ROOT/assets/google-sans-flex"
THEME_DIR=/usr/share/sddm/themes/aether
CONF=/etc/sddm.conf.d/zz-aether.conf
HOOK="sudo $THEME_DIR/scripts/sync.sh --posthook"

if [ "${EUID:-$(id -u)}" -ne 0 ]; then
    exec sudo -E -- "$0" "$@"
fi

REAL_USER="${SUDO_USER:-}"
if [ -z "$REAL_USER" ] || [ "$REAL_USER" = root ]; then
    echo "ERROR: run this as your desktop user; it re-executes itself with sudo." >&2
    exit 1
fi
REAL_HOME=$(getent passwd "$REAL_USER" | cut -d: -f6)
if [ -z "$REAL_HOME" ] || [ "$REAL_HOME" = "/" ]; then
    echo "ERROR: could not determine a home directory for $REAL_USER." >&2
    exit 1
fi

if [ ! -f "$FONT_SRC/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf" ]; then
    echo "ERROR: missing Google Sans Flex in $FONT_SRC" >&2
    exit 1
fi

# Theme code and static assets. Dynamic files (theme.conf colors, background, avatar)
# are written by sync.sh below.
install -d -o root -g root -m 0755 \
    "$THEME_DIR" \
    "$THEME_DIR/assets/google-sans-flex" \
    "$THEME_DIR/components" \
    "$THEME_DIR/singletons" \
    "$THEME_DIR/scripts"

install -o root -g root -m 0644 \
    "$SRC/Main.qml" \
    "$SRC/metadata.desktop" \
    "$SRC/aether-sddm.qmlproject" \
    "$SRC/theme.conf" \
    "$SRC/theme.conf.template" \
    "$THEME_DIR/"

cp -R "$SRC/components/." "$THEME_DIR/components/"
cp -R "$SRC/singletons/." "$THEME_DIR/singletons/"
install -o root -g root -m 0755 "$SRC/scripts/sync.sh" "$THEME_DIR/scripts/sync.sh"

install -o root -g root -m 0644 \
    "$FONT_SRC/GoogleSansFlex-VariableFont_GRAD,ROND,opsz,slnt,wdth,wght.ttf" \
    "$THEME_DIR/assets/google-sans-flex/GoogleSansFlex.ttf"
install -o root -g root -m 0644 "$FONT_SRC/LICENSE" "$THEME_DIR/assets/google-sans-flex/LICENSE"

# zz- sorts after the caelestia-sddm package's caelestia.conf, so Current=aether wins
# without editing files that another package owns.
install -d -o root -g root -m 0755 /etc/sddm.conf.d
install -o root -g root -m 0644 /dev/stdin "$CONF" <<'EOF'
[General]
GreeterEnvironment=QML_XHR_ALLOW_FILE_READ=1,QT_QPA_PLATFORM=xcb

[Theme]
Current=aether
EOF

# Point Aether's scheme/wallpaper postHook at the new theme path.
python3 - "$REAL_HOME/.config/aether/cli.json" "$HOOK" "$REAL_USER" <<'PY'
import json
import os
import pwd
import shutil
import sys
from pathlib import Path

path = Path(sys.argv[1])
hook = sys.argv[2]
user = pwd.getpwnam(sys.argv[3])

if path.exists():
    data = json.loads(path.read_text(encoding="utf-8"))
else:
    data = {}

changed = False
for section in ("theme", "wallpaper"):
    conf = data.setdefault(section, {})
    old = conf.get("postHook")
    if not old or "/sddm/themes/" in old:
        if old != hook:
            conf["postHook"] = hook
            changed = True

if changed:
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists():
        os.chown(path.parent, user.pw_uid, user.pw_gid)
    tmp = path.with_name(path.name + ".tmp")
    tmp.write_text(json.dumps(data, indent=4, ensure_ascii=False) + "\n", encoding="utf-8")
    if path.exists():
        shutil.copymode(path, tmp)
    else:
        os.chmod(tmp, 0o644)
    os.chown(tmp, user.pw_uid, user.pw_gid)
    os.replace(tmp, path)
    print(f"✓ Updated postHook in {path}")
else:
    print(f"✓ postHook in {path} already points at the Aether SDDM theme")
PY

SUDO_USER="$REAL_USER" "$THEME_DIR/scripts/sync.sh"

cat <<EOF
Installed Aether SDDM theme at $THEME_DIR
Selected via $CONF
Restart SDDM or reboot to see it, e.g.:
    sudo systemctl restart sddm
EOF
