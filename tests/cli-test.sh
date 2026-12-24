#!/usr/bin/env bash
# Exercises the in-tree command surface against throwaway XDG directories.
#
# The scheme and wallpaper writers are the code that can ruin a desktop, and every other gate
# only greps or starts QML -- neither runs `aether`. Fan-out to real apps is disabled through
# cli.json so this test never touches ~/.config/{fuzzel,htop,cava,gtk}.
set -euo pipefail

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
AETHER=$ROOT/bin/aether
WALL=$ROOT/assets/wallpapers/Gravitation.png

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

export XDG_CONFIG_HOME=$work/config
export XDG_STATE_HOME=$work/state
export XDG_CACHE_HOME=$work/cache
export XDG_DATA_HOME=$work/share
export XDG_RUNTIME_DIR=$work/run
mkdir -p "$XDG_CONFIG_HOME/aether" "$XDG_STATE_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR"
chmod 700 "$XDG_RUNTIME_DIR"

cat >"$XDG_CONFIG_HOME/aether/cli.json" <<'JSON'
{
    "theme": {
        "enableTerm": false,
        "enableHypr": true,
        "enableDiscord": false,
        "enableSpicetify": false,
        "enablePandora": false,
        "enableFuzzel": true,
        "enableBtop": false,
        "enableNvtop": false,
        "enableHtop": false,
        "enableGtk": false,
        "enableWarp": false,
        "enableChromium": false,
        "enableZed": false,
        "enableCava": false
    }
}
JSON

checks=0
check() { # check <description> <expected> <actual>
    if [ "$2" != "$3" ]; then
        printf 'FAIL: %s\n  expected: %s\n  actual:   %s\n' "$1" "$2" "$3" >&2
        exit 1
    fi
    checks=$((checks + 1))
}

scheme_state=$XDG_STATE_HOME/aether/scheme.json

"$AETHER" scheme set -n catppuccin -f mocha
read -r name flavour mode < <(python3 -c \
    'import json,sys; d=json.load(open(sys.argv[1])); print(d["name"], d["flavour"], d["mode"])' "$scheme_state")
check "scheme name is written" catppuccin "$name"
check "scheme flavour is written" mocha "$flavour"
check "scheme mode is written" dark "$mode"

# The selection background is light; without OSC 19 selecting text leaves it in the
# default light foreground and nearly unreadable (foot reads 17 as background, 19 as text).
seq_check=$(python3 - "$ROOT" "$scheme_state" <<'PY'
import json, sys
sys.path.insert(0, sys.argv[1] + "/cli")
from aether_cli.utils.theme import gen_sequences
colours = json.load(open(sys.argv[2]))["colours"]
seq = gen_sequences(colours)
fg = colours["onSecondary"]
want = f"\x1b]19;rgb:{fg[0:2]}/{fg[2:4]}/{fg[4:6]}\x1b\\"
print("ok" if want in seq and "\x1b]17;" in seq else "missing")
PY
)
check "terminal palette sets selection foreground" ok "$seq_check"

# The compositor file must be Lua even when Hyprland cannot be reached (this test has no
# socket): conf content in current.lua breaks the whole config at the next login.
check "hypr scheme is Lua" "return {" \
    "$(head -c 8 "$XDG_STATE_HOME/aether/scheme/current.lua")"

# A user-owned config is kept once before the first overwrite.
mkdir -p "$XDG_CONFIG_HOME/fuzzel"
printf 'font=MyFuzzel\n' >"$XDG_CONFIG_HOME/fuzzel/fuzzel.ini"
"$AETHER" scheme set -m dark
check "existing fuzzel config is backed up" "font=MyFuzzel" \
    "$(cat "$XDG_CONFIG_HOME/fuzzel/fuzzel.ini.aether.bak")"
check "fuzzel config is themed" "0" \
    "$(grep -c 'MyFuzzel' "$XDG_CONFIG_HOME/fuzzel/fuzzel.ini" || true)"

before=$(sha256sum "$scheme_state" | cut -d' ' -f1)
preview=$("$AETHER" scheme preview -v vibrant)
after=$(sha256sum "$scheme_state" | cut -d' ' -f1)
check "preview leaves scheme.json alone" "$before" "$after"
check "preview reports the requested variant" vibrant \
    "$(python3 -c 'import json,sys; print(json.load(sys.stdin)["variant"])' <<<"$preview")"

"$AETHER" scheme set -v vibrant
check "set applies the variant" vibrant "$("$AETHER" scheme get -v)"

if "$AETHER" wallpaper -f /nope >"$work/badwall.out" 2>&1; then
    echo "FAIL: an invalid wallpaper path was accepted" >&2
    exit 1
fi
grep -q "not a valid image or video" "$work/badwall.out"
if grep -q "Traceback" "$work/badwall.out"; then echo "FAIL: traceback for a bad wallpaper" >&2; exit 1; fi
checks=$((checks + 2))

if "$AETHER" scheme set -n dynamic >"$work/nodyn.out" 2>&1; then
    echo "FAIL: dynamic scheme accepted without a wallpaper" >&2
    exit 1
fi
grep -q "No wallpaper set" "$work/nodyn.out"
if grep -q "Traceback" "$work/nodyn.out"; then echo "FAIL: traceback for dynamic without wallpaper" >&2; exit 1; fi
checks=$((checks + 2))

"$AETHER" ipc --help | grep -q "usage: aether ipc"
checks=$((checks + 1))

"$AETHER" wallpaper -f "$WALL" -N
check "wallpaper path is written" "$WALL" "$(cat "$XDG_STATE_HOME/aether/wallpaper/path.txt")"
check "current symlink resolves to the file" "$WALL" "$(readlink -f "$XDG_STATE_HOME/aether/wallpaper/current")"
[ -s "$XDG_STATE_HOME/aether/wallpaper/thumbnail.jpg" ]
checks=$((checks + 1))

mkdir -p "$work/walls"
cp "$WALL" "$work/walls/only.png"
"$AETHER" wallpaper -r "$work/walls" -N
check "random wallpaper writes the path" "$work/walls/only.png" \
    "$(cat "$XDG_STATE_HOME/aether/wallpaper/path.txt")"

case "$("$AETHER" wallpaper -p "$WALL" -N)" in
    '{"name": "dynamic"'*) checks=$((checks + 1)) ;;
    *) echo "FAIL: wallpaper -p did not print a scheme" >&2; exit 1 ;;
esac

# The settings page greys a selector from this: catppuccin ships a light-only and a dark-only
# flavour, so the mode list has to come from the scheme data rather than a guess.
modes=$("$AETHER" scheme list | python3 -c 'import json,sys; d=json.load(sys.stdin); print(json.dumps([d["catppuccin"]["latte"]["modes"], d["catppuccin"]["mocha"]["modes"]]))')
check "scheme list reports the modes per flavour" '[["light"], ["dark"]]' "$modes"

[ -n "$("$AETHER" --version)" ]
checks=$((checks + 1))

# Window capture: explicit stableId skips the Hyprland socket, and the fakes keep the shell,
# swappy and wl-copy from touching the real desktop. The fake grim returns a tiny real PNG so
# the window renderer (padding, border, shadow) can be checked as an image, not a byte string.
# The fake `qs` records the IPC call; QS_RC=1 exercises the swappy fallback.
mkdir -p "$work/bin"
python3 -c 'import sys; from PIL import Image; Image.new("RGBA", (20, 10), (180, 40, 40, 255)).save(sys.argv[1])' "$work/window.png"
cat >"$work/bin/grim" <<'EOF'
#!/bin/sh
printf '%s' "$*" >"$GRIM_ARGS"
cat "$FAKE_WINDOW"
EOF
cat >"$work/bin/swappy" <<'EOF'
#!/bin/sh
printf '%s' "$*" >"$SWAPPY_ARGS"
if [ "$2" = "-" ]; then
    cat >"$SWAPPY_STDIN"
else
    cp "$2" "$SWAPPY_STDIN"
fi
EOF
cat >"$work/bin/qs" <<'EOF'
#!/bin/sh
printf '%s' "$*" >"$QS_ARGS"
exit "${QS_RC:-0}"
EOF
cat >"$work/bin/wl-copy" <<'EOF'
#!/bin/sh
cat >"$WL_COPY_OUT"
EOF
chmod +x "$work/bin/grim" "$work/bin/swappy" "$work/bin/qs" "$work/bin/wl-copy"

framed() {
    python3 -c 'import sys
from PIL import Image
im = Image.open(sys.argv[1])
assert im.mode == "RGBA", im.mode
assert im.size[0] > 20 and im.size[1] > 10, im.size
assert im.getpixel((0, 0))[3] == 0, im.getpixel((0, 0))
print("framed")' "$1"
}

QS_ARGS=$work/qs.args QS_RC=0 GRIM_ARGS=$work/grim.args FAKE_WINDOW=$work/window.png \
    SWAPPY_ARGS=$work/swappy.args SWAPPY_STDIN=$work/swappy.stdin \
    PATH="$work/bin:$PATH" "$AETHER" screenshot -w 180001e3
check "window capture uses grim -T" "-T 180001e3 -" "$(cat "$work/grim.args")"
editor_args=$(cat "$work/qs.args")
editor_path=${editor_args##* }
case "$editor_args" in
    *"ipc call screenshoteditor open "*.png) checks=$((checks + 1)) ;;
    *) echo "FAIL: window capture did not open the editor: $editor_args" >&2; exit 1 ;;
esac
check "window capture is rendered with padding" "framed" "$(framed "$editor_path")"

QS_ARGS=$work/qs.args QS_RC=1 GRIM_ARGS=$work/grim.args FAKE_WINDOW=$work/window.png \
    SWAPPY_ARGS=$work/swappy.args SWAPPY_STDIN=$work/swappy-fallback.png \
    PATH="$work/bin:$PATH" "$AETHER" screenshot -w 180001e3
for _ in $(seq 1 20); do [ -s "$work/swappy-fallback.png" ] && break; sleep 0.05; done
check "editor failure falls back to swappy" "-f" "$(cut -d' ' -f1 "$work/swappy.args")"
check "swappy receives the rendered capture" "framed" "$(framed "$work/swappy-fallback.png")"

GRIM_ARGS=$work/grim.args FAKE_WINDOW=$work/window.png WL_COPY_OUT=$work/wl-copy.out \
    PATH="$work/bin:$PATH" "$AETHER" screenshot -w 180001e3 --clipboard
check "window clipboard is rendered too" "framed" "$(framed "$work/wl-copy.out")"

cat >"$XDG_CONFIG_HOME/aether/shell.json" <<'JSON'
{"aether":{"windowFrame":{"followWm":false,"rounding":0,"borderSize":0,"shadowEnabled":false,"borderColor":"rgba(0, 0, 0, 0)","shadowColor":"rgba(0, 0, 0, 0)"}}}
JSON
QS_ARGS=$work/qs.args QS_RC=1 GRIM_ARGS=$work/grim.args FAKE_WINDOW=$work/window.png \
    SWAPPY_ARGS=$work/swappy.args SWAPPY_STDIN=$work/swappy-custom.png \
    PATH="$work/bin:$PATH" "$AETHER" screenshot -w 180001e3
for _ in $(seq 1 20); do [ -s "$work/swappy-custom.png" ] && break; sleep 0.05; done
custom_size=$(python3 -c 'import sys; from PIL import Image; im = Image.open(sys.argv[1]); print(f"{im.size[0]}x{im.size[1]}")' "$work/swappy-custom.png")
check "custom frame can disable the frame" "20x10" "$custom_size"

cat >"$XDG_CONFIG_HOME/aether/shell.json" <<'JSON'
{"aether":{"windowFrame":{"followWm":false,"rounding":0,"borderSize":0,"shadowEnabled":true,"shadowRange":8,"shadowPower":2,"shadowOffsetX":0,"shadowOffsetY":4,"borderColor":"rgba(0, 0, 0, 0)","shadowColor":"rgba(0, 0, 0, 0.5)"}}}
JSON
QS_ARGS=$work/qs.args QS_RC=1 GRIM_ARGS=$work/grim.args FAKE_WINDOW=$work/window.png \
    SWAPPY_ARGS=$work/swappy.args SWAPPY_STDIN=$work/swappy-shadow.png \
    PATH="$work/bin:$PATH" "$AETHER" screenshot -w 180001e3
for _ in $(seq 1 20); do [ -s "$work/swappy-shadow.png" ] && break; sleep 0.05; done
shadow=$(python3 -c 'import sys
from PIL import Image
im = Image.open(sys.argv[1])
x = im.size[0] // 2
row = 12 + 10  # padding is the 12px shadow reach below; the window is 20x10 above this row
reach = 8 + 4  # range, stretched by the vertical offset
got = [im.getpixel((x, row + d))[3] for d in range(0, 8)]
want = [round(128 * (1 - (d + 0.5) / reach) ** 2) for d in range(0, 8)]
assert all(abs(a - b) <= 6 for a, b in zip(got, want)), (got, want)
assert all(b < a for a, b in zip(got, got[1:])), got  # no full-alpha plateau under the window
print("profile-ok")' "$work/swappy-shadow.png")
check "shadow follows Hyprland falloff" "profile-ok" "$shadow"

scale=$(python3 -c 'import sys
sys.path.insert(0, sys.argv[1] + "/cli")
from io import BytesIO
from PIL import Image
from aether_cli.utils.windowshot import WindowStyle, render
buf = BytesIO()
Image.new("RGBA", (400, 300), (0, 0, 0, 255)).save(buf, "PNG")
raw = buf.getvalue()
def canvas(scale):
    style = WindowStyle(rounding=0, border_size=0, shadow_range=15, shadow_power=4,
                        shadow_color=(0, 0, 0, 255), shadow_offset=(0, 0), shadow_scale=scale)
    return Image.open(BytesIO(render(raw, style))).size
# Hyprland scales the window box grown by range, so the reach is 15, 13 and 0 pixels.
print(canvas(1.0) == (430, 330) and canvas(0.99) == (426, 326) and canvas(0.5) == (400, 300))' "$ROOT")
check "shadow scale shrinks the reach like Hyprland" "True" "$scale"

frame_masks=$(python3 - "$ROOT" <<'PY'
import sys
from io import BytesIO
from PIL import Image
sys.path.insert(0, sys.argv[1] + "/cli")
from aether_cli.utils.windowshot import WindowStyle, render

def png(color, size):
    buf = BytesIO()
    Image.new("RGBA", size, color).save(buf, "PNG")
    return buf.getvalue()

body = Image.open(BytesIO(render(
    png((0, 200, 0, 128), (40, 40)),
    WindowStyle(rounding=10, border_size=2, border_color=(0, 0, 0, 0),
                shadow_enabled=True, shadow_range=8, shadow_power=2,
                shadow_color=(0, 0, 0, 255), shadow_offset=(0, 0)),
))).convert("RGBA")
center = body.size[0] // 2, body.size[1] // 2
# Shadow is cut out under translucent content; border=2 puts content at (22,22).
assert body.getpixel(center)[3] == 128, body.getpixel(center)
# The content keeps the full 10px rounding the compositor uses (not rounding - border).
assert Image.open(BytesIO(render(
    png((255, 255, 255, 255), (40, 40)),
    WindowStyle(rounding=10, border_size=2, border_color=(0, 0, 0, 0),
                shadow_enabled=False),
))).convert("RGBA").getpixel((5, 5))[3] > 0
# Hyprland's linear-light premultiplication keeps the 16/255 scheme shadow visible.
lit = Image.open(BytesIO(render(
    png((0, 0, 0, 255), (20, 10)),
    WindowStyle(rounding=10, border_size=0, border_color=(0, 0, 0, 0),
                shadow_enabled=True, shadow_range=8, shadow_power=3,
                shadow_color=(81, 94, 129, 16), shadow_offset=(0, 0), shadow_cm=True),
))).convert("RGBA")
assert lit.getpixel((18, 7))[3] > 20, lit.getpixel((18, 7))
assert max(lit.getpixel((18, 7))[:3]) > 200, lit.getpixel((18, 7))
print("frame-ok")
PY
)
check "shadow cuts out under content and border keeps content rounding" "frame-ok" "$frame_masks"

# The Firefox extensions (CaelestiaFox, Caelestia Startpage, caelestia-tab) connect to native
# messaging hosts named caelestiafox and caelestia_tab. Aether ships its own hosts reading
# Aether's state instead of ~/.local/state/caelestia.
HOME=$work/home XDG_CONFIG_HOME=$work/config XDG_DATA_HOME=$work/share \
    "$AETHER" browser install >/dev/null
check "browser install writes the caelestiafox manifest" "yes" \
    "$([ -f "$work/home/.mozilla/native-messaging-hosts/caelestiafox.json" ] && echo yes)"
check "browser install writes the caelestia_tab manifest" "yes" \
    "$([ -f "$work/config/mozilla/native-messaging-hosts/caelestia_tab.json" ] && echo yes)"
check "browser install allows the startpage extension" "yes" \
    "$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print("yes" if "start-page@caelestia.org" in d["allowed_extensions"] else "no")' "$work/home/.mozilla/native-messaging-hosts/caelestiafox.json")"
check "browser manifest points at an executable wrapper" "yes" \
    "$(python3 -c 'import json,os,sys; d=json.load(open(sys.argv[1])); print("yes" if os.access(d["path"], os.X_OK) else "no")' "$work/home/.mozilla/native-messaging-hosts/caelestiafox.json")"

mkdir -p "$XDG_STATE_HOME/aether/wallpaper"
printf '%s' "$work/window.png" >"$XDG_STATE_HOME/aether/wallpaper/path.txt"
ln -sfn "$work/window.png" "$XDG_STATE_HOME/aether/wallpaper/current"
cat >"$XDG_STATE_HOME/aether/scheme.json" <<'JSON'
{"name":"dynamic","flavour":"default","mode":"dark","variant":"tonalspot","colours":{"primary":"ff0000","surface":"000000","onSurface":"ffffff"}}
JSON
host_result=$(python3 - "$ROOT/cli/aether_cli/native_host.py" "$XDG_STATE_HOME" <<'PY'
import json, os, struct, subprocess, sys, time

host, state = sys.argv[1], sys.argv[2]
env = dict(os.environ)

def start(protocol):
    return subprocess.Popen(
        [sys.executable, host, protocol],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        env=env,
    )

def read_message(proc):
    header = proc.stdout.read(4)
    assert len(header) == 4, header
    (size,) = struct.unpack("<I", header)
    body = proc.stdout.read(size)
    return json.loads(body)

def frame(message):
    data = json.dumps(message).encode()
    return struct.pack("<I", len(data)) + data

fox = start("caelestiafox")
message = read_message(fox)
assert message["name"] == "dynamic" and message["colours"]["primary"] == "ff0000", message
fox.stdin.close()
fox.wait(timeout=5)

tab = start("caelestia_tab")
topics = {}
chunks = []
while "wallpaper" not in topics:
    message = read_message(tab)
    if "part" in message:
        chunks.append(message["data"])
        if len(chunks) < message["parts"]:
            continue
        message = json.loads("".join(chunks))
        chunks = []
    if "topic" in message:
        topics[message["topic"]] = message["value"]
assert topics["scheme"]["mode"] == "dark", topics
assert topics["wallpaper"]["url"].startswith("data:image/jpeg;base64,"), topics["wallpaper"]

tab.stdin.write(frame({"topic": "savedSettings", "command": "save", "settings": {"theme": "x"}}))
tab.stdin.flush()
deadline = time.time() + 3
while time.time() < deadline:
    if os.path.exists(os.path.join(state, "aether", "caelestia-tab.json")):
        break
    time.sleep(0.05)
saved = json.load(open(os.path.join(state, "aether", "caelestia-tab.json")))
assert saved["settings"]["theme"] == "x", saved
tab.stdin.close()
tab.wait(timeout=5)
print("host-ok")
PY
)
check "native hosts read Aether state and push scheme plus wallpaper" "host-ok" "$host_result"

# `aether hypr install` owns a destructive step (moving ~/.config/hypr), so the layout it
# produces and the backup it promises are checked here.
mkdir -p "$XDG_CONFIG_HOME/hypr/scheme"
printf 'return { user = true }\n' >"$XDG_CONFIG_HOME/hypr/hyprland.lua"
printf 'return {}\n' >"$XDG_CONFIG_HOME/hypr/scheme/current.lua"
printf 'n\n' | LANG=C LC_ALL=C "$AETHER" hypr install >"$work/hypr-cancel.out" 2>&1
grep -q "Install Aether's Hyprland config with these steps?" "$work/hypr-cancel.out" && checks=$((checks + 1))
grep -q "Cancelled; no configuration was changed." "$work/hypr-cancel.out" && checks=$((checks + 1))
check "hypr install cancel keeps the old config" "return { user = true }" "$(cat "$XDG_CONFIG_HOME/hypr/hyprland.lua")"
check "hypr install cancel creates no backup" "0" "$(ls -d "$XDG_CONFIG_HOME"/hypr.aether-backup.* 2>/dev/null | wc -l)"
LANG=zh_CN.UTF-8 LC_ALL=zh_CN.UTF-8 "$AETHER" hypr install -y >"$work/hypr-install.out" 2>&1
check "hypr install links hyprland.lua" "$ROOT/hypr/hyprland.lua" "$(readlink "$XDG_CONFIG_HOME/hypr/hyprland.lua")"
check "hypr install links the module directory" "$ROOT/hypr/hyprland" "$(readlink "$XDG_CONFIG_HOME/hypr/hyprland")"
check "hypr install keeps scheme a real directory" "yes" "$([ -d "$XDG_CONFIG_HOME/hypr/scheme" ] && [ ! -L "$XDG_CONFIG_HOME/hypr/scheme" ] && echo yes)"
check "hypr install links scheme/default.lua" "$ROOT/hypr/scheme/default.lua" "$(readlink "$XDG_CONFIG_HOME/hypr/scheme/default.lua")"
check "hypr install keeps the old scheme colours" "return {}" "$(cat "$XDG_CONFIG_HOME/hypr/scheme/current.lua")"
backup=$(ls -d "$XDG_CONFIG_HOME"/hypr.aether-backup.* 2>/dev/null | head -1)
check "hypr install backs the old config up" "return { user = true }" "$(cat "$backup/hyprland.lua" 2>/dev/null)"
for needle in "这个安装器做了什么" "hypr-vars.lua 的作用" "如何添加自定义配置" "Nexus > Hyprland > 用户配置"; do
    grep -q "$needle" "$work/hypr-install.out" || { echo "FAIL: missing reminder: $needle" >&2; exit 1; }
    checks=$((checks + 1))
done
LANG=C LC_ALL=C "$AETHER" hypr install >"$work/hypr-install-again.out" 2>&1
check "hypr install is idempotent" "1" "$(ls -d "$XDG_CONFIG_HOME"/hypr.aether-backup.* 2>/dev/null | wc -l)"
grep -q "already points at" "$work/hypr-install-again.out" && checks=$((checks + 1))
for needle in "What this installer does" "What hypr-vars.lua does" "Custom configuration" "Nexus > Hyprland > User configuration"; do
    grep -q "$needle" "$work/hypr-install-again.out" || { echo "FAIL: missing reminder: $needle" >&2; exit 1; }
    checks=$((checks + 1))
done

# aetherfox used to be installed by a standalone shell script that silently replaced files.
# The CLI must list what it will overwrite, keep backups, and restore them on uninstall.
fox_src=$work/aetherfox-src
fox_profile=$work/aetherfox-profile
fox_root=$work/aetherfox-root
mkdir -p "$fox_src/chrome/JS" "$fox_src/system/firefox/defaults/pref"
mkdir -p "$fox_profile/chrome" "$fox_root/usr/lib/firefox"
printf 'new chrome\n' >"$fox_src/chrome/userChrome.css"
printf 'new script\n' >"$fox_src/chrome/JS/aether-sync.uc.mjs"
printf 'new user.js\n' >"$fox_src/user.js"
printf 'new config\n' >"$fox_src/system/firefox/config.js"
printf 'new pref\n' >"$fox_src/system/firefox/defaults/pref/config-prefs.js"
printf 'old user.js\n' >"$fox_profile/user.js"
printf 'old config\n' >"$fox_root/usr/lib/firefox/config.js"

printf 'n\n' | LANG=C LC_ALL=C FIREFOX_PROFILE="$fox_profile" \
    AETHERFOX_SOURCE="$fox_src" AETHERFOX_SYSTEM_ROOT="$fox_root" \
    "$AETHER" aetherfox install >"$work/fox-cancel.out" 2>&1
grep -q "Warning: these existing files will be overwritten:" "$work/fox-cancel.out" && checks=$((checks + 1))
grep -q "$fox_profile/user.js" "$work/fox-cancel.out" && checks=$((checks + 1))
grep -q "$fox_root/usr/lib/firefox/config.js" "$work/fox-cancel.out" && checks=$((checks + 1))
grep -q "Cancelled; no files were changed." "$work/fox-cancel.out" && checks=$((checks + 1))
check "aetherfox cancel leaves existing files alone" "old user.js" "$(cat "$fox_profile/user.js")"
check "aetherfox cancel installs nothing" "no" "$([ -e "$fox_profile/chrome/userChrome.css" ] && echo yes || echo no)"

LANG=zh_CN.UTF-8 LC_ALL=zh_CN.UTF-8 FIREFOX_PROFILE="$fox_profile" \
    AETHERFOX_SOURCE="$fox_src" AETHERFOX_SYSTEM_ROOT="$fox_root" \
    "$AETHER" aetherfox install -y >"$work/fox-install.out" 2>&1
grep -q "警告：以下现有文件将被覆盖：" "$work/fox-install.out" && checks=$((checks + 1))
check "aetherfox install writes chrome files" "new chrome" "$(cat "$fox_profile/chrome/userChrome.css")"
check "aetherfox install writes nested chrome files" "new script" "$(cat "$fox_profile/chrome/JS/aether-sync.uc.mjs")"
check "aetherfox install overwrites user.js" "new user.js" "$(cat "$fox_profile/user.js")"
check "aetherfox install writes system files" "new config|new pref" \
    "$(cat "$fox_root/usr/lib/firefox/config.js")|$(cat "$fox_root/usr/lib/firefox/defaults/pref/config-prefs.js")"
check "aetherfox install records backups" "yes" \
    "$([ -n "$(ls -A "$XDG_STATE_HOME/aether/aetherfox/backups" 2>/dev/null)" ] && echo yes || echo no)"

printf 'n\n' | LANG=C LC_ALL=C FIREFOX_PROFILE="$fox_profile" \
    "$AETHER" aetherfox uninstall >"$work/fox-uninstall-cancel.out" 2>&1
grep -q "Cancelled; no files were changed." "$work/fox-uninstall-cancel.out" && checks=$((checks + 1))
check "aetherfox uninstall cancel keeps installed files" "new user.js" "$(cat "$fox_profile/user.js")"

LANG=C LC_ALL=C FIREFOX_PROFILE="$fox_profile" AETHERFOX_SYSTEM_ROOT="$fox_root" \
    "$AETHER" aetherfox uninstall -y >"$work/fox-uninstall.out" 2>&1
check "aetherfox uninstall restores the old user.js" "old user.js" "$(cat "$fox_profile/user.js")"
check "aetherfox uninstall restores the old system config" "old config" "$(cat "$fox_root/usr/lib/firefox/config.js")"
check "aetherfox uninstall removes installed files" "no" \
    "$([ -e "$fox_profile/chrome/userChrome.css" ] || [ -e "$fox_root/usr/lib/firefox/defaults/pref/config-prefs.js" ] && echo yes || echo no)"
check "aetherfox uninstall clears its manifest" "no" \
    "$([ -e "$XDG_STATE_HOME/aether/aetherfox/installed.json" ] && echo yes || echo no)"

if "$AETHER" screenshot -w 1 -r >"$work/window-region.out" 2>&1; then
    echo "FAIL: --window and --region were accepted together" >&2
    exit 1
fi
grep -q "cannot be used together" "$work/window-region.out"
checks=$((checks + 1))

printf 'PASS: %d check(s)\n' "$checks"
