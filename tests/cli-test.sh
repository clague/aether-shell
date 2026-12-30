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
        "enableKvantum": false,
        "enableKonsole": false,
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

score_cache=$(find "$XDG_CACHE_HOME/aether/schemes" -name score.json -print -quit)
check "wallpaper score cache stores an integer" "yes" \
    "$([[ -n "$score_cache" && "$(cat "$score_cache")" =~ ^[0-9]+$ ]] && echo yes || echo no)"
touch -d '1 hour ago' "$score_cache"
score_before=$(stat -c %Y "$score_cache")
"$AETHER" wallpaper -p "$WALL" -N >/dev/null
check "wallpaper score cache is reused" "$score_before" "$(stat -c %Y "$score_cache")"

mkdir -p "$XDG_CONFIG_HOME/hyprmoncfg/profiles"
cat >"$XDG_CONFIG_HOME/hyprmoncfg/profiles/test.json" <<'JSON'
{"name":"__test_draft","outputs":[{"name":"DP-1","key":"dp1","width":2560,"height":1440,"refresh":60,"scale":1,"transform":0,"x":0,"y":0,"enabled":true}]}
JSON
python3 "$ROOT/scripts/display-draft.py" __test_draft '{"DP-1":{"disabled":true,"x":10}}'
draft_info=$(python3 - "$XDG_CONFIG_HOME/hyprmoncfg/profiles/test.json" <<'PY2'
import json, sys
o = json.load(open(sys.argv[1]))["outputs"][0]
print(str(o["width"]) + "x" + str(o["height"]) + "@" + str(int(o["refresh"])), str(o["enabled"]), o["x"])
PY2
)
check "display draft applies patches" "2560x1440@60 False 10" "$draft_info"

fonts_conf=$XDG_CONFIG_HOME/fontconfig/conf.d/60-aether-app-fonts.conf
fonts_restore=$XDG_STATE_HOME/aether/app-fonts-restore.json
mkdir -p "$(dirname "$fonts_conf")"
printf '<!-- aether-app-fonts -->\n<fontconfig/>\n' >"$fonts_conf"
printf '{broken json' >"$fonts_restore"
fonts_rc=0
python3 "$ROOT/scripts/app-fonts.py" off >/dev/null 2>&1 || fonts_rc=$?
check "app-fonts off survives a corrupt restore file" "0" "$fonts_rc"
check "app-fonts off removes its marker config" "no" \
    "$([ -e "$fonts_conf" ] && echo yes || echo no)"
check "app-fonts off drops the corrupt restore state" "no" \
    "$([ -e "$fonts_restore" ] && echo yes || echo no)"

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

shot_cache=$XDG_CACHE_HOME/aether/screenshots
mkdir -p "$shot_cache"
printf 'old' >"$shot_cache/old.png"
touch -d '8 days ago' "$shot_cache/old.png"
printf 'keep' >"$shot_cache/keep.png"
PYTHONPATH="$ROOT/cli" python3 -c 'from aether_cli.subcommands.screenshot import prune_cache; prune_cache()'
check "screenshot cache prunes expired files" "no" \
    "$([ -e "$shot_cache/old.png" ] && echo yes || echo no)"
check "screenshot cache keeps recent files" "yes" \
    "$([ -e "$shot_cache/keep.png" ] && echo yes || echo no)"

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
printf 'n\n' | LANG=C LC_ALL=C FIREFOX_PROFILE="$fox_profile" \
    AETHERFOX_SOURCE= \
    "$AETHER" aetherfox install >"$work/fox-download-cancel.out" 2>&1
grep -q "Cancelled; no files were changed." "$work/fox-download-cancel.out" && checks=$((checks + 1))
if grep -q "Downloading aetherfox" "$work/fox-download-cancel.out"; then
    echo "FAIL: aetherfox downloaded before the user confirmed" >&2
    exit 1
fi
checks=$((checks + 1))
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

# A file created by aetherfox has no backup. If the user edits it and reinstalls, the edit
# must still be backed up and restored by uninstall instead of being deleted.
fox_edit_profile=$work/aetherfox-edit-profile
mkdir -p "$fox_edit_profile"
LANG=C LC_ALL=C FIREFOX_PROFILE="$fox_edit_profile" \
    AETHERFOX_SOURCE="$fox_src" AETHERFOX_SYSTEM_ROOT="$fox_root" \
    "$AETHER" aetherfox install -y >"$work/fox-edit-install.out" 2>&1
printf 'my custom user.js\n' >"$fox_edit_profile/user.js"
LANG=C LC_ALL=C FIREFOX_PROFILE="$fox_edit_profile" \
    AETHERFOX_SOURCE="$fox_src" AETHERFOX_SYSTEM_ROOT="$fox_root" \
    "$AETHER" aetherfox install -y >"$work/fox-edit-reinstall.out" 2>&1
check "aetherfox reinstall overwrites the theme copy" "new user.js" \
    "$(cat "$fox_edit_profile/user.js")"
LANG=C LC_ALL=C FIREFOX_PROFILE="$fox_edit_profile" AETHERFOX_SYSTEM_ROOT="$fox_root" \
    "$AETHER" aetherfox uninstall -y >"$work/fox-edit-uninstall.out" 2>&1
check "aetherfox uninstall restores edits made after a clean install" "my custom user.js" \
    "$(cat "$fox_edit_profile/user.js" 2>/dev/null)"

# `aether sddm install` and `aether sddm setup`: manual fallbacks that wrap the aether-sddm
# scripts. They warn that the package manager is preferred, confirm before doing anything,
# and setup forwards --no-sddm-config and prefers an installed aether-sddm-setup.
sddm_src=$work/aether-sddm-src
sddm_theme=$work/aether-sddm-theme
sddm_bin=$work/aether-sddm-bin
mkdir -p "$sddm_src/scripts" "$sddm_theme" "$sddm_bin"
cat >"$sddm_src/install.sh" <<'SH'
#!/bin/sh
printf 'install:%s\n' "$*" >>"$AETHER_SDDM_TEST_LOG"
SH
cat >"$sddm_src/scripts/setup.sh" <<'SH'
#!/bin/sh
printf 'setup:%s\n' "$*" >>"$AETHER_SDDM_TEST_LOG"
SH
cat >"$sddm_bin/aether-sddm-setup" <<'SH'
#!/bin/sh
printf 'installed-setup:%s\n' "$*" >>"$AETHER_SDDM_TEST_LOG"
SH
chmod +x "$sddm_src/install.sh" "$sddm_src/scripts/setup.sh" "$sddm_bin/aether-sddm-setup"
sddm_log=$work/aether-sddm.log
: >"$sddm_log"

printf 'n\n' | AETHER_SDDM_THEME_DIR="$sddm_theme" AETHER_SDDM_SOURCE="$sddm_src" \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=C LC_ALL=C \
    "$AETHER" sddm install >"$work/sddm-install-cancel.out" 2>&1
grep -q "aether-sddm-git" "$work/sddm-install-cancel.out" && checks=$((checks + 1))
grep -q "Cancelled; no files were changed." "$work/sddm-install-cancel.out" && checks=$((checks + 1))
check "sddm install cancel runs no script" "" "$(cat "$sddm_log")"

AETHER_SDDM_THEME_DIR="$sddm_theme" AETHER_SDDM_SOURCE= \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=C LC_ALL=C \
    "$AETHER" sddm install --source "$sddm_src" -y >"$work/sddm-install.out" 2>&1
grep -q "aether-sddm-git" "$work/sddm-install.out" && checks=$((checks + 1))
check "sddm install runs the companion install.sh" "install:" "$(cat "$sddm_log")"

printf 'n\n' | AETHER_SDDM_THEME_DIR="$sddm_theme" AETHER_SDDM_SOURCE= \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=C LC_ALL=C \
    "$AETHER" sddm install >"$work/sddm-download-cancel.out" 2>&1
grep -q "Cancelled; no files were changed." "$work/sddm-download-cancel.out" && checks=$((checks + 1))
if grep -q "Downloading aether-sddm" "$work/sddm-download-cancel.out"; then
    echo "FAIL: sddm install downloaded before the user confirmed" >&2
    exit 1
fi
checks=$((checks + 1))

: >"$sddm_log"
printf 'n\n' | AETHER_SDDM_THEME_DIR="$sddm_theme" AETHER_SDDM_SOURCE="$sddm_src" \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=C LC_ALL=C \
    "$AETHER" sddm setup >"$work/sddm-setup-cancel.out" 2>&1
grep -q "aether-sddm-git" "$work/sddm-setup-cancel.out" && checks=$((checks + 1))
grep -q "Cancelled; no files were changed." "$work/sddm-setup-cancel.out" && checks=$((checks + 1))
check "sddm setup cancel runs no script" "" "$(cat "$sddm_log")"

AETHER_SDDM_THEME_DIR="$sddm_theme" AETHER_SDDM_SOURCE="$sddm_src" \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=C LC_ALL=C \
    "$AETHER" sddm setup --no-sddm-config -y >"$work/sddm-setup.out" 2>&1
grep -q "aether-sddm-git" "$work/sddm-setup.out" && checks=$((checks + 1))
check "sddm setup forwards --no-sddm-config" "setup:--no-sddm-config" "$(cat "$sddm_log")"

: >"$sddm_log"
PATH="$sddm_bin:$PATH" AETHER_SDDM_THEME_DIR="$sddm_theme" AETHER_SDDM_SOURCE= \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=C LC_ALL=C \
    "$AETHER" sddm setup -y >"$work/sddm-setup-installed.out" 2>&1
check "sddm setup prefers the installed aether-sddm-setup" "installed-setup:" "$(cat "$sddm_log")"

sddm_missing_rc=0
PATH="$sddm_bin:$PATH" AETHER_SDDM_THEME_DIR="$work/sddm-no-theme" AETHER_SDDM_SOURCE= \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=C LC_ALL=C \
    "$AETHER" sddm setup -y >"$work/sddm-setup-missing.out" 2>&1 || sddm_missing_rc=$?
check "sddm setup fails when the theme is not installed" "1" "$sddm_missing_rc"
grep -q "not installed" "$work/sddm-setup-missing.out" && checks=$((checks + 1))

: >"$sddm_log"
AETHER_SDDM_THEME_DIR="$sddm_theme" AETHER_SDDM_SOURCE="$sddm_src" \
    AETHER_SDDM_TEST_LOG="$sddm_log" LANG=zh_CN.UTF-8 LC_ALL=zh_CN.UTF-8 \
    "$AETHER" sddm install -y >"$work/sddm-install-zh.out" 2>&1
grep -q "包管理器" "$work/sddm-install-zh.out" && checks=$((checks + 1))

# Shell completion: `aether completion` prints the static scripts, `__complete` derives
# subcommands, options and dynamic scheme values from the same parser.
for shell_name in bash zsh fish; do
    case "$shell_name" in
        bash) comp_file=$ROOT/cli/aether_cli/completions/aether.bash ;;
        zsh) comp_file=$ROOT/cli/aether_cli/completions/_aether ;;
        fish) comp_file=$ROOT/cli/aether_cli/completions/aether.fish ;;
    esac
    "$AETHER" completion "$shell_name" | cmp -s - "$comp_file" || {
        echo "FAIL: aether completion $shell_name differs from $comp_file" >&2
        exit 1
    }
    checks=$((checks + 1))
done
bash -n "$ROOT/cli/aether_cli/completions/aether.bash" && checks=$((checks + 1))
if command -v zsh >/dev/null; then
    zsh -n "$ROOT/cli/aether_cli/completions/_aether" && checks=$((checks + 1))
    comp_zsh=$(PATH="$work/comp-bin:$PATH" zsh -fc '
        autoload -Uz compinit
        compinit -u -d "$1/zcompdump"
        source "$2"
        print -r -- "${_comps[aether]}"
    ' _ "$work" "$ROOT/cli/aether_cli/completions/_aether" 2>/dev/null)
    check "zsh completion registers aether" "_aether" "$comp_zsh"
fi
if command -v fish >/dev/null; then
    fish -n "$ROOT/cli/aether_cli/completions/aether.fish" && checks=$((checks + 1))
fi

comp_bin=$work/comp-bin
mkdir -p "$comp_bin" "$work/comp-fish-config" "$work/comp-fish-data"
ln -sf "$AETHER" "$comp_bin/aether"
comp_bash=$(PATH="$comp_bin:$PATH" bash -c '
    source "$1"
    COMP_WORDS=(aether sddm ""); COMP_CWORD=2; _aether
    printf "%s\n" "${COMPREPLY[@]}"
    COMP_WORDS=(aether scheme set -n cat); COMP_CWORD=4; _aether
    printf "%s\n" "${COMPREPLY[@]}"
' bash "$ROOT/cli/aether_cli/completions/aether.bash")
printf '%s\n' "$comp_bash" | grep -qx 'install' && checks=$((checks + 1))
printf '%s\n' "$comp_bash" | grep -qx 'setup' && checks=$((checks + 1))
printf '%s\n' "$comp_bash" | grep -qx 'catppuccin' && checks=$((checks + 1))
if command -v fish >/dev/null; then
    comp_fish=$(COMP_FILE="$ROOT/cli/aether_cli/completions/aether.fish" \
        PATH="$comp_bin:$PATH" XDG_CONFIG_HOME="$work/comp-fish-config" \
        XDG_DATA_HOME="$work/comp-fish-data" \
        fish -c 'source "$COMP_FILE"; complete -C "aether sddm "' 2>/dev/null)
    printf '%s\n' "$comp_fish" | cut -f1 | grep -qx 'install' && checks=$((checks + 1))
    printf '%s\n' "$comp_fish" | cut -f1 | grep -qx 'setup' && checks=$((checks + 1))
    printf '%s\n' "$comp_fish" | grep -q $'^install\tmanually install' && checks=$((checks + 1))
    comp_fish_scheme=$(COMP_FILE="$ROOT/cli/aether_cli/completions/aether.fish" \
        PATH="$comp_bin:$PATH" XDG_CONFIG_HOME="$work/comp-fish-config" \
        XDG_DATA_HOME="$work/comp-fish-data" \
        fish -c 'source "$COMP_FILE"; complete -C "aether scheme set -n cat"' 2>/dev/null)
    printf '%s\n' "$comp_fish_scheme" | cut -f1 | grep -qx 'catppuccin' && checks=$((checks + 1))
fi

comp_sddm=$("$AETHER" __complete -- sddm "")
printf '%s\n' "$comp_sddm" | grep -qx 'install' && checks=$((checks + 1))
printf '%s\n' "$comp_sddm" | grep -qx 'setup' && checks=$((checks + 1))
comp_names=$("$AETHER" __complete -- scheme set -n ca)
printf '%s\n' "$comp_names" | grep -qx 'catppuccin' && checks=$((checks + 1))
comp_flavours=$("$AETHER" __complete -- scheme set -n catppuccin -f m)
printf '%s\n' "$comp_flavours" | grep -qx 'macchiato' && checks=$((checks + 1))
printf '%s\n' "$comp_flavours" | grep -qx 'mocha' && checks=$((checks + 1))
comp_options=$("$AETHER" __complete -- sddm install --s)
printf '%s\n' "$comp_options" | grep -qx -- '--source' && checks=$((checks + 1))
comp_fix=$("$AETHER" __complete -- doctor fix r)
printf '%s\n' "$comp_fix" | grep -qx 'rfkill' && checks=$((checks + 1))
comp_desc=$("$AETHER" __complete --descriptions -- sddm install --s)
printf '%s\n' "$comp_desc" | grep -q $'^--source\tlocal aether-sddm checkout' && checks=$((checks + 1))
"$AETHER" --help >"$work/help-completion.txt" 2>&1
grep -q 'completion' "$work/help-completion.txt" && checks=$((checks + 1))
if grep -q '__complete' "$work/help-completion.txt"; then
    echo "FAIL: internal __complete leaked into --help" >&2
    exit 1
fi
checks=$((checks + 1))

# `aether hypr restore`: cancel, no backup, normal restore, latest selection, and a current
# config containing files the user added after install.
restore_cfg=$work/restore-config
mkdir -p "$restore_cfg/hypr/scheme"
printf 'return { old = true }\n' >"$restore_cfg/hypr/hyprland.lua"
printf 'return { colours = true }\n' >"$restore_cfg/hypr/scheme/current.lua"
XDG_CONFIG_HOME=$restore_cfg LANG=C LC_ALL=C "$AETHER" hypr install -y >"$work/restore-install.out" 2>&1
restore_backup=$(ls -d "$restore_cfg"/hypr.aether-backup.* | head -1)
check "hypr restore fixture backed up old config" "return { old = true }" \
    "$(cat "$restore_backup/hyprland.lua")"
older_backup=$restore_cfg/hypr.aether-backup.19990101-000000
mkdir -p "$older_backup"
printf 'return { older = true }\n' >"$older_backup/hyprland.lua"
printf 'my notes\n' >"$restore_cfg/hypr/notes.txt"
printf 'n\n' | XDG_CONFIG_HOME=$restore_cfg LANG=C LC_ALL=C \
    "$AETHER" hypr restore >"$work/restore-cancel.out" 2>&1
grep -q "Restore plan" "$work/restore-cancel.out" && checks=$((checks + 1))
grep -q "contains files not created by Aether" "$work/restore-cancel.out" && checks=$((checks + 1))
grep -q "Cancelled; no configuration was changed." "$work/restore-cancel.out" && checks=$((checks + 1))
check "hypr restore cancel keeps links" "$ROOT/hypr/hyprland.lua" \
    "$(readlink "$restore_cfg/hypr/hyprland.lua")"
check "hypr restore cancel keeps user notes" "my notes" "$(cat "$restore_cfg/hypr/notes.txt")"
check "hypr restore cancel keeps backups" "2" \
    "$(ls -d "$restore_cfg"/hypr.aether-backup.* 2>/dev/null | wc -l)"

XDG_CONFIG_HOME=$restore_cfg LANG=zh_CN.UTF-8 LC_ALL=zh_CN.UTF-8 \
    "$AETHER" hypr restore -y >"$work/restore-run.out" 2>&1
check "hypr restore restores the latest backup" "return { old = true }" \
    "$(cat "$restore_cfg/hypr/hyprland.lua")"
check "hypr restore restores the old scheme" "return { colours = true }" \
    "$(cat "$restore_cfg/hypr/scheme/current.lua")"
check "hypr restore removes Aether links" "no" \
    "$([ -L "$restore_cfg/hypr/hyprland.lua" ] && echo yes || echo no)"
check "hypr restore consumes the restored backup" "1" \
    "$(ls -d "$restore_cfg"/hypr.aether-backup.* 2>/dev/null | wc -l)"
check "hypr restore keeps the older backup" "return { older = true }" \
    "$(cat "$older_backup/hyprland.lua")"
restore_displaced=$(ls -d "$restore_cfg"/hypr.aether-replaced.* | head -1)
check "hypr restore moves user files aside safely" "my notes" \
    "$(cat "$restore_displaced/notes.txt")"
grep -q "$restore_displaced" "$work/restore-run.out" && checks=$((checks + 1))
grep -q "没有删除任何文件" "$work/restore-run.out" && checks=$((checks + 1))

explicit_backup=$restore_cfg/hypr.aether-backup.20000101-000000
mkdir -p "$explicit_backup"
printf 'return { explicit = true }\n' >"$explicit_backup/hyprland.lua"
XDG_CONFIG_HOME=$restore_cfg LANG=C LC_ALL=C \
    "$AETHER" hypr restore -y "$explicit_backup" >"$work/restore-explicit.out" 2>&1
check "hypr restore accepts an explicit backup" "return { explicit = true }" \
    "$(cat "$restore_cfg/hypr/hyprland.lua")"
check "hypr restore consumes the explicit backup" "no" \
    "$([ -e "$explicit_backup" ] && echo yes || echo no)"

not_backup=$restore_cfg/not-a-backup
mkdir -p "$not_backup"
printf 'keep me\n' >"$not_backup/keep.txt"
reject_backup_rc=0
XDG_CONFIG_HOME=$restore_cfg LANG=C LC_ALL=C \
    "$AETHER" hypr restore -y "$not_backup" >"$work/restore-reject.out" 2>&1 || reject_backup_rc=$?
check "hypr restore rejects a non-backup path" "1" "$reject_backup_rc"
grep -q "not a valid hypr backup" "$work/restore-reject.out" && checks=$((checks + 1))
check "hypr restore leaves a rejected path alone" "keep me" \
    "$(cat "$not_backup/keep.txt")"

clean_cfg=$work/clean-restore-config
mkdir -p "$clean_cfg"
XDG_CONFIG_HOME=$clean_cfg LANG=C LC_ALL=C "$AETHER" hypr install -y >/dev/null 2>&1
clean_backup=$clean_cfg/hypr.aether-backup.19990102-000000
mkdir -p "$clean_backup"
printf 'return { clean = true }\n' >"$clean_backup/hyprland.lua"
XDG_CONFIG_HOME=$clean_cfg LANG=C LC_ALL=C \
    "$AETHER" hypr restore -y >"$work/restore-clean.out" 2>&1
check "hypr restore restores from an Aether-only config" "return { clean = true }" \
    "$(cat "$clean_cfg/hypr/hyprland.lua")"
check "hypr restore leaves no displaced dir for Aether-only config" "0" \
    "$(ls -d "$clean_cfg"/hypr.aether-replaced.* 2>/dev/null | wc -l)"

mkdir -p "$work/no-backup-config"
restore_none_rc=0
XDG_CONFIG_HOME=$work/no-backup-config LANG=C LC_ALL=C \
    "$AETHER" hypr restore >"$work/restore-none.out" 2>&1 || restore_none_rc=$?
check "hypr restore without a backup fails" "1" "$restore_none_rc"
grep -q "no hypr.aether-backup" "$work/restore-none.out" && checks=$((checks + 1))
if grep -q "Traceback" "$work/restore-none.out"; then
    echo "FAIL: traceback for restore without a backup" >&2
    exit 1
fi
checks=$((checks + 1))

# `aether doctor`: human summary, JSON passthrough, exit status on bad checks, the new
# companion checks, and a safe fix in a temporary state directory.
doctor_home=$work/doctor-home
doctor_cfg=$work/doctor-config
doctor_state=$work/doctor-state
doctor_data=$work/doctor-data
doctor_cache=$work/doctor-cache
doctor_bin=$work/doctor-bin
mkdir -p "$doctor_home/.config/hypr" "$doctor_cfg/hypr" "$doctor_cfg/aether" \
    "$doctor_state" "$doctor_data" "$doctor_cache" "$doctor_bin"
printf -- '-- decoy\n' >"$doctor_home/.config/hypr/hyprland.lua"
printf -- '-- hypr-vars\n' >"$doctor_cfg/hypr/hyprland.lua"
ln -s "$(command -v python3)" "$doctor_bin/python3"
cat >"$doctor_bin/systemctl" <<'EOF'
#!/bin/sh
echo active
EOF
cat >"$doctor_bin/rfkill" <<'EOF'
#!/bin/sh
exit 0
EOF
cat >"$doctor_bin/nmcli" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$doctor_bin/systemctl" "$doctor_bin/rfkill" "$doctor_bin/nmcli"

doctor_clean_rc=0
env -i PATH="$doctor_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$doctor_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor --json >"$work/doctor.json" 2>"$work/doctor.err" || doctor_clean_rc=$?
check "doctor clean environment exits zero" "0" "$doctor_clean_rc"
doctor_json=$(python3 - "$work/doctor.json" <<'PY'
import json, sys
checks = {c["id"]: c for c in json.load(open(sys.argv[1]))}
assert checks["hypr_config"]["status"] == "ok", checks["hypr_config"]
assert checks["aetherfox"]["status"] == "info", checks["aetherfox"]
assert checks["sddm_theme"]["status"] == "info", checks["sddm_theme"]
assert not any(c["status"] == "bad" for c in checks.values()), [
    c for c in checks.values() if c["status"] == "bad"
]
print("doctor-json-ok")
PY
)
check "doctor --json reports the companion checks" "doctor-json-ok" "$doctor_json"

doctor_fallback_home=$work/doctor-fallback-home
doctor_fallback_cfg=$work/doctor-fallback-cwd
mkdir -p "$doctor_fallback_home/.config/hypr" "$doctor_fallback_cfg"
printf -- '-- hypr-vars\n' >"$doctor_fallback_home/.config/hypr/hyprland.lua"
(
    cd "$doctor_fallback_cfg"
    env -i PATH="$doctor_bin" HOME="$doctor_fallback_home" XDG_CONFIG_HOME= \
        XDG_STATE_HOME="$doctor_state" XDG_DATA_HOME="$doctor_data" \
        XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
        AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
        "$AETHER" doctor --json >"$work/doctor-fallback.json" 2>&1
)
doctor_fallback=$(python3 - "$work/doctor-fallback.json" <<'PY'
import json, sys
checks = {c["id"]: c for c in json.load(open(sys.argv[1]))}
assert checks["hypr_config"]["status"] == "ok", checks["hypr_config"]
print("doctor-fallback-ok")
PY
)
check "doctor uses ~/.config when XDG_CONFIG_HOME is empty" \
    "doctor-fallback-ok" "$doctor_fallback"

env -i PATH="$doctor_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$doctor_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor >"$work/doctor.txt" 2>&1
grep -q "\[ok\] Hyprland config: Aether's Hyprland config is installed" "$work/doctor.txt" && checks=$((checks + 1))
grep -q "\[info\] aetherfox: Not installed" "$work/doctor.txt" && checks=$((checks + 1))
grep -q "\[info\] SDDM theme: Aether SDDM theme is not installed" "$work/doctor.txt" && checks=$((checks + 1))
grep -q "problem(s)" "$work/doctor.txt" && checks=$((checks + 1))

doctor_bad_bin=$work/doctor-bad-bin
mkdir -p "$doctor_bad_bin"
ln -s "$(command -v python3)" "$doctor_bad_bin/python3"
cp "$doctor_bin/rfkill" "$doctor_bin/nmcli" "$doctor_bad_bin/"
cat >"$doctor_bad_bin/systemctl" <<'EOF'
#!/bin/sh
echo inactive
exit 3
EOF
chmod +x "$doctor_bad_bin/systemctl"
doctor_bad_rc=0
env -i PATH="$doctor_bad_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$doctor_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor --json >"$work/doctor-bad.json" 2>"$work/doctor-bad.err" || doctor_bad_rc=$?
check "doctor exits nonzero when a check is bad" "1" "$doctor_bad_rc"
python3 - "$work/doctor-bad.json" <<'PY'
import json, sys
checks = json.load(open(sys.argv[1]))
assert any(c["status"] == "bad" for c in checks), checks
PY
checks=$((checks + 1))

doctor_missing_home=$work/doctor-missing-home
doctor_cfg2=$work/doctor-config2
doctor_state2=$work/doctor-state2
mkdir -p "$doctor_missing_home" "$doctor_cfg2/aether" \
    "$doctor_state2/aether/aetherfox" "$work/doctor-sddm"
printf '{"profiles":{"/tmp/profile":{"entries":[]}}}\n' \
    >"$doctor_state2/aether/aetherfox/installed.json"
python3 - "$doctor_cfg2/aether/cli.json" "$work/doctor-sddm/scripts/sync.sh" <<'PY'
import json, sys
hook = "sudo " + sys.argv[2] + " --posthook"
json.dump({"theme": {"postHook": hook}, "wallpaper": {"postHook": hook}}, open(sys.argv[1], "w"))
PY
env -i PATH="$doctor_bin" HOME="$doctor_missing_home" XDG_CONFIG_HOME="$doctor_cfg2" \
    XDG_STATE_HOME="$doctor_state2" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor --json >"$work/doctor-configured.json" 2>&1
doctor_configured=$(python3 - "$work/doctor-configured.json" <<'PY'
import json, sys
checks = {c["id"]: c for c in json.load(open(sys.argv[1]))}
assert checks["hypr_config"]["status"] == "warn", checks["hypr_config"]
assert checks["aetherfox"]["status"] == "ok", checks["aetherfox"]
assert checks["sddm_theme"]["status"] == "ok", checks["sddm_theme"]
print("doctor-configured-ok")
PY
)
check "doctor detects missing Hyprland, installed aetherfox and synced SDDM" \
    "doctor-configured-ok" "$doctor_configured"
env -i PATH="$doctor_bin" HOME="$doctor_missing_home" XDG_CONFIG_HOME="$work/doctor-config3" \
    XDG_STATE_HOME="$doctor_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor --json >"$work/doctor-sddm-unsynced.json" 2>&1
doctor_sddm=$(python3 - "$work/doctor-sddm-unsynced.json" <<'PY'
import json, sys
checks = {c["id"]: c for c in json.load(open(sys.argv[1]))}
assert checks["sddm_theme"]["status"] == "warn", checks["sddm_theme"]
print("doctor-sddm-unsynced-ok")
PY
)
check "doctor notices an installed SDDM theme without postHooks" \
    "doctor-sddm-unsynced-ok" "$doctor_sddm"

doctor_fix_rc=0
env -i PATH="$doctor_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$doctor_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor fix crashes >"$work/doctor-fix.out" 2>&1 || doctor_fix_rc=$?
check "doctor fix succeeds" "0" "$doctor_fix_rc"
grep -q "Crashes dismissed" "$work/doctor-fix.out" && checks=$((checks + 1))
check "doctor fix writes only in the temporary state" "yes" \
    "$([ -s "$doctor_state/aether/doctor-crashes-dismissed" ] && echo yes || echo no)"
doctor_fix_fail_rc=0
env -i PATH="$doctor_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$doctor_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor fix keep not-a-uuid >"$work/doctor-fix-fail.out" 2>&1 || doctor_fix_fail_rc=$?
check "doctor fix failure exits nonzero" "1" "$doctor_fix_fail_rc"
grep -q "That profile is not listed any more" "$work/doctor-fix-fail.out" && checks=$((checks + 1))

# A coredump line starts with '-' (or '*') before the date. Treating it as unparseable used
# to stamp every old crash with "now", so "Dismiss" never took effect.
crash_bin=$work/doctor-crash-bin
mkdir -p "$crash_bin"
ln -s "$(command -v python3)" "$crash_bin/python3"
cp "$doctor_bin/systemctl" "$doctor_bin/rfkill" "$doctor_bin/nmcli" "$crash_bin/"
crash_time=$(LC_ALL=C date -d '1 hour ago' '+%a %Y-%m-%d %H:%M:%S %Z')
cat >"$crash_bin/coredumpctl" <<EOF
#!/bin/sh
printf '%s\n' "-                                $crash_time  581186 1000 1000 SIGABRT present /usr/bin/Hyprland 12.1M"
EOF
chmod +x "$crash_bin/coredumpctl"
crash_state=$work/doctor-crash-state
mkdir -p "$crash_state"
env -i PATH="$crash_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$crash_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor --json >"$work/crash-before.json" 2>&1
crash_before=$(python3 - "$work/crash-before.json" <<'PY'
import json, sys
checks = {c["id"]: c for c in json.load(open(sys.argv[1]))}
print(checks["crashes"]["status"])
PY
)
check "doctor sees a recent coredump entry" "warn" "$crash_before"
env -i PATH="$crash_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$crash_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor fix crashes >/dev/null 2>&1
env -i PATH="$crash_bin" HOME="$doctor_home" XDG_CONFIG_HOME="$doctor_cfg" \
    XDG_STATE_HOME="$crash_state" XDG_DATA_HOME="$doctor_data" \
    XDG_CACHE_HOME="$doctor_cache" LANG=C LC_ALL=C \
    AETHER_SDDM_THEME_DIR="$work/doctor-sddm" \
    "$AETHER" doctor --json >"$work/crash-after.json" 2>&1
crash_after=$(python3 - "$work/crash-after.json" <<'PY'
import json, sys
checks = {c["id"]: c for c in json.load(open(sys.argv[1]))}
print(checks["crashes"]["status"])
PY
)
check "dismissed coredump entries stay dismissed" "ok" "$crash_after"

# `aether setup`: cancel changes nothing; -y installs Hyprland config and (when a Firefox
# profile exists) aetherfox, and prints the SDDM instructions. Re-running reports completed
# steps and skips them.
setup_home=$work/setup-home
setup_cfg=$work/setup-config
setup_state=$work/setup-state
setup_data=$work/setup-data
setup_cache=$work/setup-cache
mkdir -p "$setup_home" "$setup_cfg/aether" "$setup_cfg/hypr" "$setup_state" \
    "$setup_data" "$setup_cache"
printf 'return { user = true }\n' >"$setup_cfg/hypr/hyprland.lua"
printf 'n\n' | HOME="$setup_home" XDG_CONFIG_HOME="$setup_cfg" \
    XDG_STATE_HOME="$setup_state" XDG_DATA_HOME="$setup_data" \
    XDG_CACHE_HOME="$setup_cache" LANG=C LC_ALL=C FIREFOX_PROFILE= \
    "$AETHER" setup >"$work/setup-cancel.out" 2>&1
grep -q "Cancelled; no configuration was changed." "$work/setup-cancel.out" && checks=$((checks + 1))
check "setup cancel keeps existing hypr config" "return { user = true }" \
    "$(cat "$setup_cfg/hypr/hyprland.lua")"
check "setup cancel creates no backup" "0" \
    "$(ls -d "$setup_cfg"/hypr.aether-backup.* 2>/dev/null | wc -l)"
check "setup cancel installs no aetherfox" "no" \
    "$([ -e "$setup_state/aether/aetherfox/installed.json" ] && echo yes || echo no)"

setup_fox_src=$work/setup-fox-src
setup_fox_profile=$work/setup-fox-profile
setup_fox_root=$work/setup-fox-root
mkdir -p "$setup_fox_src/chrome/JS" "$setup_fox_src/system/firefox/defaults/pref" \
    "$setup_fox_profile/chrome" "$setup_fox_root/usr/lib/firefox"
printf 'new chrome\n' >"$setup_fox_src/chrome/userChrome.css"
printf 'new script\n' >"$setup_fox_src/chrome/JS/aether-sync.uc.mjs"
printf 'new user.js\n' >"$setup_fox_src/user.js"
printf 'new config\n' >"$setup_fox_src/system/firefox/config.js"
printf 'new pref\n' >"$setup_fox_src/system/firefox/defaults/pref/config-prefs.js"
printf 'old user.js\n' >"$setup_fox_profile/user.js"
HOME="$setup_home" XDG_CONFIG_HOME="$setup_cfg" XDG_STATE_HOME="$setup_state" \
    XDG_DATA_HOME="$setup_data" XDG_CACHE_HOME="$setup_cache" \
    LANG=C LC_ALL=C FIREFOX_PROFILE="$setup_fox_profile" \
    AETHERFOX_SOURCE="$setup_fox_src" AETHERFOX_SYSTEM_ROOT="$setup_fox_root" \
    AETHER_SDDM_THEME_DIR="$work/setup-sddm" \
    "$AETHER" setup -y >"$work/setup-run.out" 2>&1
check "setup links the Hyprland config" "$ROOT/hypr/hyprland.lua" \
    "$(readlink "$setup_cfg/hypr/hyprland.lua")"
setup_backup=$(ls -d "$setup_cfg"/hypr.aether-backup.* | head -1)
check "setup backs up the old hypr config" "return { user = true }" \
    "$(cat "$setup_backup/hyprland.lua")"
check "setup installs aetherfox when a profile is found" "new chrome" \
    "$(cat "$setup_fox_profile/chrome/userChrome.css")"
check "setup installs aetherfox system files" "new config" \
    "$(cat "$setup_fox_root/usr/lib/firefox/config.js")"
grep -q "aether-sddm-git" "$work/setup-run.out" && checks=$((checks + 1))
grep -q "aether-sddm-setup" "$work/setup-run.out" && checks=$((checks + 1))
grep -q "Log out and back in" "$work/setup-run.out" && checks=$((checks + 1))
check "setup shows the files aetherfox will overwrite" "yes" \
    "$(grep -q 'Warning: these existing files will be overwritten:' "$work/setup-run.out" &&
        grep -q "$setup_fox_profile/user.js" "$work/setup-run.out" && echo yes || echo no)"

backups_before=$(ls -d "$setup_cfg"/hypr.aether-backup.* | wc -l)
HOME="$setup_home" XDG_CONFIG_HOME="$setup_cfg" XDG_STATE_HOME="$setup_state" \
    XDG_DATA_HOME="$setup_data" XDG_CACHE_HOME="$setup_cache" \
    LANG=C LC_ALL=C FIREFOX_PROFILE="$setup_fox_profile" \
    AETHERFOX_SOURCE="$setup_fox_src" AETHERFOX_SYSTEM_ROOT="$setup_fox_root" \
    AETHER_SDDM_THEME_DIR="$work/setup-sddm" \
    "$AETHER" setup -y >"$work/setup-again.out" 2>&1
grep -q "already installed; skipping" "$work/setup-again.out" && checks=$((checks + 1))
check "setup rerun does not add another backup" "$backups_before" \
    "$(ls -d "$setup_cfg"/hypr.aether-backup.* | wc -l)"

setup_nofox_home=$work/setup-nofox-home
setup_nofox_cfg=$work/setup-nofox-config
setup_nofox_state=$work/setup-nofox-state
mkdir -p "$setup_nofox_home" "$setup_nofox_cfg" "$setup_nofox_state"
HOME="$setup_nofox_home" XDG_CONFIG_HOME="$setup_nofox_cfg" \
    XDG_STATE_HOME="$setup_nofox_state" XDG_DATA_HOME="$setup_data" \
    XDG_CACHE_HOME="$setup_cache" LANG=C LC_ALL=C FIREFOX_PROFILE= \
    "$AETHER" setup -y >"$work/setup-nofox.out" 2>&1
grep -q "No Firefox profile found; skipping aetherfox." "$work/setup-nofox.out" && checks=$((checks + 1))
check "setup skips aetherfox without a Firefox profile" "no" \
    "$([ -e "$setup_nofox_state/aether/aetherfox/installed.json" ] && echo yes || echo no)"

setup_int_cfg=$work/setup-int-config
setup_int_state=$work/setup-int-state
mkdir -p "$setup_int_cfg" "$setup_int_state"
printf 'y\ny\nn\n' | HOME="$setup_nofox_home" XDG_CONFIG_HOME="$setup_int_cfg" \
    XDG_STATE_HOME="$setup_int_state" XDG_DATA_HOME="$setup_data" \
    XDG_CACHE_HOME="$setup_cache" LANG=C LC_ALL=C \
    FIREFOX_PROFILE="$setup_fox_profile" AETHERFOX_SOURCE="$setup_fox_src" \
    AETHERFOX_SYSTEM_ROOT="$setup_fox_root" \
    "$AETHER" setup >"$work/setup-interactive.out" 2>&1
check "setup interactive installs hypr" "$ROOT/hypr/hyprland.lua" \
    "$(readlink "$setup_int_cfg/hypr/hyprland.lua")"
grep -q "Skipped aetherfox." "$work/setup-interactive.out" && checks=$((checks + 1))
check "setup interactive honours skipping aetherfox" "no" \
    "$([ -e "$setup_int_state/aether/aetherfox/installed.json" ] && echo yes || echo no)"
setup_order=$(python3 - "$work/setup-interactive.out" "$setup_fox_profile/user.js" <<'PY'
import sys
text = open(sys.argv[1]).read()
path = sys.argv[2]
warning = "Warning: these existing files will be overwritten:"
prompt = "Install aetherfox into"
ok = (
    warning in text
    and path in text
    and prompt in text
    and text.index(warning) < text.index(path) < text.index(prompt)
)
print("yes" if ok else "no")
PY
)
check "setup shows overwrite files before asking to install aetherfox" "yes" "$setup_order"

wifi_bin=$work/wifi-bin
wifi_dbus=$work/wifi-dbus
mkdir -p "$wifi_bin" "$wifi_dbus"
cat >"$wifi_dbus/dbus.py" <<'PY'
import os


class DBusException(Exception):
    pass


class String(str):
    pass


class UInt32(int):
    pass


class Dictionary(dict):
    def __init__(self, value=(), signature=None, **kwargs):
        super().__init__(value, **kwargs)


class Connection:
    def GetSettings(self):
        return {"802-11-wireless-security": {"key-mgmt": "wpa-psk"}}

    def Update2(self, data, flags):
        psk = data["802-11-wireless-security"]["psk"]
        with open(os.environ["FAKE_PSK_OUT"], "w") as handle:
            handle.write(str(psk))


class Settings:
    def GetConnectionByUuid(self, uuid):
        return "/org/freedesktop/NetworkManager/Settings/1"


class _Object:
    pass


class SystemBus:
    def get_object(self, service, path):
        return _Object()


def Interface(obj, name):
    if name.endswith(".Connection"):
        return Connection()
    return Settings()
PY
cat >"$wifi_bin/nmcli" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_NM_LOG"
case "$*" in
  "-g connection.uuid connection show id "*) echo "test-uuid" ;;
  "--wait 45 connection up "*)
    if [ -n "${FAKE_NM_UP_ERROR:-}" ]; then
      printf '%s\n' "$FAKE_NM_UP_ERROR" >&2
      exit 1
    fi
    ;;
esac
exit 0
SH
chmod +x "$wifi_bin/nmcli"

wifi_log=$work/wifi-nm.log
wifi_psk=$work/wifi-psk
WIFI_PASSWORD='p@ss:with\slash' WIFI_HIDDEN=1 PATH="$wifi_bin:$PATH" \
    PYTHONPATH="$wifi_dbus" FAKE_NM_LOG="$wifi_log" FAKE_PSK_OUT="$wifi_psk" \
    "$ROOT/scripts/wifi-connect.sh" HiddenNet >/dev/null 2>&1
check "hidden wifi profile is marked hidden" "yes" \
    "$(grep -q '802-11-wireless.hidden yes' "$wifi_log" && echo yes || echo no)"
check "hidden wifi password reaches NetworkManager intact" 'p@ss:with\slash' "$(cat "$wifi_psk")"
check "hidden wifi password stays out of argv" "no" \
    "$(grep -qF 'p@ss:with\slash' "$wifi_log" && echo yes || echo no)"
wifi_passwd_file=$(awk '/passwd-file/{print $NF}' "$wifi_log" | tail -1)
check "hidden wifi temp password file is removed" "no" \
    "$([ -e "$wifi_passwd_file" ] && echo yes || echo no)"

wifi_fail_log=$work/wifi-fail-nm.log
wifi_fail_psk=$work/wifi-fail-psk
wifi_fail_rc=0
WIFI_PASSWORD='wrong-password' WIFI_HIDDEN=1 PATH="$wifi_bin:$PATH" \
    PYTHONPATH="$wifi_dbus" FAKE_NM_LOG="$wifi_fail_log" FAKE_PSK_OUT="$wifi_fail_psk" \
    FAKE_NM_UP_ERROR='Secrets were required, but not provided' \
    "$ROOT/scripts/wifi-connect.sh" HiddenNet >/dev/null 2>&1 || wifi_fail_rc=$?
check "hidden wifi wrong password reports exit 11" "11" "$wifi_fail_rc"

wifi_missing_rc=0
PATH="$wifi_bin:$PATH" PYTHONPATH="$wifi_dbus" FAKE_NM_LOG="$wifi_fail_log" \
    FAKE_PSK_OUT="$wifi_fail_psk" \
    "$ROOT/scripts/wifi-connect.sh" MissingNet >/dev/null 2>&1 || wifi_missing_rc=$?
check "missing visible wifi reports exit 12" "12" "$wifi_missing_rc"

hotspot_log=$work/hotspot-nm.log
hotspot_psk=$work/hotspot-psk
printf 'hotspot-pass-1234\n' | PATH="$wifi_bin:$PATH" PYTHONPATH="$wifi_dbus" \
    FAKE_NM_LOG="$hotspot_log" FAKE_PSK_OUT="$hotspot_psk" \
    python3 "$ROOT/cli/aether_cli/utils/nm_hotspot.py" wlan0 HotspotName bg >/dev/null 2>&1
check "hotspot script saves the password" "hotspot-pass-1234" "$(cat "$hotspot_psk")"
check "hotspot script creates an AP profile" "yes" \
    "$(grep -q '802-11-wireless.mode ap' "$hotspot_log" && grep -q 'ipv4.method shared' "$hotspot_log" && echo yes || echo no)"
check "hotspot password stays out of argv" "no" \
    "$(grep -qF 'hotspot-pass-1234' "$hotspot_log" && echo yes || echo no)"

profile_bin=$work/profile-bin
profile_dbus=$work/profile-dbus
mkdir -p "$profile_bin" "$profile_dbus"
cat >"$profile_dbus/dbus.py" <<'PY'
import os


class DBusException(Exception):
    pass


class String(str):
    pass


class UInt32(int):
    pass


class Dictionary(dict):
    def __init__(self, value=(), signature=None, **kwargs):
        super().__init__(value, **kwargs)


class Connection:
    def GetSettings(self):
        return {"802-11-wireless-security": {"key-mgmt": "wpa-psk"}}

    def Update2(self, data, flags):
        with open(os.environ["FAKE_SECRETS_OUT"], "w") as handle:
            for section, props in sorted(data.items()):
                for key, val in sorted(props.items()):
                    handle.write(f"{section}.{key}={val}\n")


class Settings:
    def GetConnectionByUuid(self, uuid):
        return "/org/freedesktop/NetworkManager/Settings/1"


class _Object:
    pass


class SystemBus:
    def get_object(self, service, path):
        return _Object()


def Interface(obj, name):
    if name.endswith(".Connection"):
        return Connection()
    return Settings()
PY
cat >"$profile_bin/nmcli" <<'SH'
#!/bin/sh
printf '%s\n' "$*" >>"$FAKE_NM_LOG"
case "$*" in
  "-g connection.uuid connection show "*) echo "test-uuid" ;;
esac
exit 0
SH
chmod +x "$profile_bin/nmcli"

profile_log=$work/profile-nm.log
profile_secrets=$work/profile-secrets
NM_PROFILE_SPEC='{"ssid":"Campus","security":"wpa-eap","eapMethod":"peap","identity":"alice","password":"corp-secret"}' \
    PATH="$profile_bin:$PATH" PYTHONPATH="$profile_dbus" \
    FAKE_NM_LOG="$profile_log" FAKE_SECRETS_OUT="$profile_secrets" \
    python3 "$ROOT/cli/aether_cli/utils/nm_profile.py" add >/dev/null 2>&1
check "enterprise profile is created with EAP settings" "yes" \
    "$(grep -q '802-1x.eap peap' "$profile_log" && grep -q '802-1x.identity alice' "$profile_log" && echo yes || echo no)"
check "enterprise password reaches NetworkManager" "802-1x.password=corp-secret" \
    "$(grep '^802-1x.password=' "$profile_secrets")"
check "enterprise password stays out of argv" "no" \
    "$(grep -qF 'corp-secret' "$profile_log" && echo yes || echo no)"

profile_secrets=$work/profile-secrets-update
NM_SECRETS='{"802-11-wireless-security.psk":"new-wifi-secret"}' \
    PATH="$profile_bin:$PATH" PYTHONPATH="$profile_dbus" \
    FAKE_NM_LOG="$profile_log" FAKE_SECRETS_OUT="$profile_secrets" \
    python3 "$ROOT/cli/aether_cli/utils/nm_profile.py" secrets "Campus" >/dev/null 2>&1
check "password update reaches NetworkManager" "802-11-wireless-security.psk=new-wifi-secret" \
    "$(grep '^802-11-wireless-security.psk=' "$profile_secrets")"
check "password update stays out of argv" "no" \
    "$(grep -qF 'new-wifi-secret' "$profile_log" && echo yes || echo no)"

if "$AETHER" screenshot -w 1 -r >"$work/window-region.out" 2>&1; then
    echo "FAIL: --window and --region were accepted together" >&2
    exit 1
fi
grep -q "cannot be used together" "$work/window-region.out"
checks=$((checks + 1))

# Kvantum recoloring: inert without kvantum.kvconfig; when configured, recolors a copy of
# the base theme into Kvantum/Aether/, backs up kvantum.kvconfig once, remembers the base
# name across switches, and leaves the original base theme untouched.
kv_result=$(python3 - "$ROOT" "$work/kv-test" <<'PY'
import os, sys
from pathlib import Path

sys.path.insert(0, sys.argv[1] + "/cli")
base_tmp = Path(sys.argv[2])
cfg = base_tmp / "config"
state = base_tmp / "state"
os.environ["XDG_CONFIG_HOME"] = str(cfg)
os.environ["XDG_STATE_HOME"] = str(state)

import aether_cli.utils.paths as paths
import aether_cli.utils.kvantum as kv

paths.config_dir = cfg
paths.c_state_dir = state / "aether"
kv.config_dir = cfg
kv.c_state_dir = state / "aether"

dark_colours = {
    "background": "130d09", "onBackground": "f7e2d3",
    "surface": "130d09", "onSurface": "f7e2d3", "onSurfaceVariant": "baa89b",
    "surfaceContainerLowest": "000000", "surfaceContainerLow": "19120c",
    "surfaceContainer": "211811", "surfaceContainerHigh": "271e16",
    "surfaceContainerHighest": "2f241a",
    "outline": "837267", "outlineVariant": "53453b",
    "primary": "f2bc90", "onPrimary": "5c3816",
    "primaryContainer": "714a27", "onPrimaryContainer": "ffddc4",
    "secondary": "e3c0a5", "secondaryContainer": "4e3723",
    "tertiary": "fffadf", "error": "f97758",
}
light_colours = {
    "background": "fff8f5", "onBackground": "1d1612",
    "surface": "fff8f5", "onSurface": "1d1612", "onSurfaceVariant": "53453b",
    "surfaceContainerLowest": "ffffff", "surfaceContainerLow": "faf0ea",
    "surfaceContainer": "f4e7df", "surfaceContainerHigh": "eee0d6",
    "surfaceContainerHighest": "e8d9ce",
    "outline": "837267", "outlineVariant": "d7c3b5",
    "primary": "8c4f1d", "onPrimary": "ffffff",
    "primaryContainer": "ffddc4", "onPrimaryContainer": "321700",
    "secondary": "715641", "secondaryContainer": "ffdcc2",
    "tertiary": "65612a", "error": "ba1a1a",
}

# 1. Inert when Kvantum is not configured
kv.apply_kvantum(dark_colours, "dark")
assert not (cfg / "Kvantum").exists(), "should not create Kvantum dir"

# 2. Seed a sample Kvantum base theme
base_dir = cfg / "Kvantum" / "SampleDark"
base_dir.mkdir(parents=True)
orig_kv = """[GeneralColors]
window.color=#1c202f
base.color=#151d2b
highlight.color=#008080
text.color=#d3dae3
highlight.text.color=#ffffff
disabled.text.color=#586379
link.visited.color=#008080

[PanelButtonTool]
text.normal.color=#d3dae3
text.disabled.color=#d3dae374
text.toggle.color=#e8f0fa
"""
orig_svg = """<svg>
<rect fill="#000000"/>
<rect fill="#1c202f"/>
<rect fill="#008080"/>
<rect fill="#4e51ac"/>
<rect fill="#d3dae3"/>
</svg>
"""
(base_dir / "SampleDark.kvconfig").write_text(orig_kv)
(base_dir / "SampleDark.svg").write_text(orig_svg)
kv_conf = cfg / "Kvantum" / "kvantum.kvconfig"
kv_conf.write_text("[General]\ntheme=SampleDark\n")

# 3. First apply (dark)
kv.apply_kvantum(dark_colours, "dark")
assert "theme=Aether" in kv_conf.read_text()
assert "theme=SampleDark" in (cfg / "Kvantum" / "kvantum.kvconfig.aether.bak").read_text()
assert (state / "aether" / "kvantum-base.txt").read_text().strip() == "SampleDark"

out_kv = (cfg / "Kvantum" / "Aether" / "Aether.kvconfig").read_text()
assert "window.color=#130d09" in out_kv, out_kv
assert "highlight.color=#714a27" in out_kv, out_kv
assert "highlight.text.color=#ffddc4" in out_kv, out_kv
assert "text.disabled.color=#83726774" in out_kv, out_kv
assert "text.toggle.color=#ffddc4" in out_kv, out_kv

out_svg = (cfg / "Kvantum" / "Aether" / "Aether.svg").read_text()
assert "#000000" in out_svg, out_svg
assert "#008080" not in out_svg, out_svg
assert "#1c202f" not in out_svg, out_svg
assert "#130d09" in out_svg, out_svg
assert (base_dir / "SampleDark.kvconfig").read_text() == orig_kv
assert (base_dir / "SampleDark.svg").read_text() == orig_svg

# 4. Second apply (light) still uses remembered SampleDark base
kv.apply_kvantum(light_colours, "light")
assert (state / "aether" / "kvantum-base.txt").read_text().strip() == "SampleDark"
out_kv_light = (cfg / "Kvantum" / "Aether" / "Aether.kvconfig").read_text()
assert "window.color=#fff8f5" in out_kv_light, out_kv_light
assert "text.color=#1d1612" in out_kv_light, out_kv_light
assert "highlight.color=#ffddc4" in out_kv_light, out_kv_light
assert "highlight.text.color=#321700" in out_kv_light, out_kv_light
print("kvantum-ok")
PY
)
check "kvantum recoloring syncs config and SVG from base theme" "kvantum-ok" "$kv_result"

konsole_result=$(python3 - "$ROOT" "$work/konsole-test" <<'PY'
import json, sys
from pathlib import Path

sys.path.insert(0, sys.argv[1] + "/cli")
base_tmp = Path(sys.argv[2])
cfg_tmp = base_tmp / "config"
data_tmp = base_tmp / "data"

import aether_cli.utils.kvantum as kv
import aether_cli.utils.paths as paths
import aether_cli.utils.theme as theme

paths.config_dir = cfg_tmp
kv.config_dir = cfg_tmp
theme.config_dir = cfg_tmp
theme.data_dir = data_tmp
theme.get_config = lambda: json.loads((cfg_tmp / "aether" / "cli.json").read_text()) if (cfg_tmp / "aether" / "cli.json").is_file() else {}

colours = {
    "background": "130d09", "onBackground": "f7e2d3",
    "surface": "130d09", "onSurface": "f7e2d3", "onSurfaceVariant": "baa89b",
    "surfaceContainerLow": "19120c", "surfaceContainer": "211811",
    "primary": "f2bc90",
    "term0": "353433", "term1": "e37100", "term2": "ffc075", "term3": "ffe0c7",
    "term4": "b9ab66", "term5": "ee9464", "term6": "f6c06e", "term7": "ecd4c1",
    "term8": "b29f91", "term9": "ff8a29", "term10": "ffd6aa", "term11": "fff2e8",
    "term12": "d8bd92", "term13": "fcac80", "term14": "ffd49a", "term15": "ffffff",
}

# 1. Default fallback without Kvantum or shell.json transparency
theme.apply_konsole(colours)
path = data_tmp / "konsole" / "Aether.colorscheme"
assert path.is_file()
content = path.read_text()
assert "[Background]\nColor=19,13,9" in content, content
assert "[Foreground]\nColor=247,226,211" in content, content
assert "Description=Aether" in content
assert "Opacity=1\n" in content, content
assert "Blur=false\n" in content, content
for i in range(8):
    assert f"[Color{i}]\n" in content
    assert f"[Color{i}Faint]\n" in content
    assert f"[Color{i}Intense]\n" in content

# 2. Fallback to shell.json appearance.transparency.base when Kvantum is absent
(cfg_tmp / "aether").mkdir(parents=True, exist_ok=True)
(cfg_tmp / "aether" / "shell.json").write_text(json.dumps({"appearance": {"transparency": {"enabled": True, "base": 0.8118}}}))
theme.apply_konsole(colours)
assert "Opacity=0.81\n" in path.read_text(), path.read_text()

# 3. Kvantum translucent_windows + reduce_window_opacity wins over shell.json
kv_dir = cfg_tmp / "Kvantum" / "Aether"
kv_dir.mkdir(parents=True, exist_ok=True)
(cfg_tmp / "Kvantum" / "kvantum.kvconfig").write_text("[General]\ntheme=Aether\n")
(kv_dir / "Aether.kvconfig").write_text("[%General]\ntranslucent_windows=true\nreduce_window_opacity=25\n")
theme.apply_konsole(colours)
assert "Opacity=0.75\n" in path.read_text(), path.read_text()

# 4. Explicit cli.json theme.konsoleOpacity / konsoleBlur wins over all
(cfg_tmp / "aether" / "cli.json").write_text(json.dumps({"theme": {"konsoleOpacity": 0.9, "konsoleBlur": True}}))
theme.apply_konsole(colours)
override_text = path.read_text()
assert "Opacity=0.9\n" in override_text, override_text
assert "Blur=true\n" in override_text, override_text
print("konsole-ok")
PY
)
check "konsole colorscheme syncs opacity from Kvantum, shell.json, or cli.json" "konsole-ok" "$konsole_result"

printf 'PASS: %d check(s)\n' "$checks"
