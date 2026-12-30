#!/usr/bin/env bash
# Build and run the C++ plugin tests in tests/.
#
#   ./tests/plugin-test.sh              # all of them
#   ./tests/plugin-test.sh ukey2        # just the ones whose name matches
#   BUILD_DIR=/path/to/build ./tests/plugin-test.sh
#
# The plugin has no test target -- upstream ships none, and adding one would put
# project-owned code in an upstream-shaped path (rule 5). These live in  instead and
# link the tree's own sources directly, which is enough for anything that is a plain class.
#
# Three build details this exists to get right:
#
#   * Arch's Qt6 is built with -mno-direct-extern-access and anything linking it must be
#     too, or the link fails on "copy relocation against non-copyable protected symbol".
#   * moc output is taken from BUILD_DIR's autogen directory rather than regenerated, so a
#     test always matches the headers the real build saw. Its hashed directory name is
#     found by locating a known moc file, never hardcoded.
#   * Generated protobuf sources and the tests themselves compile with -w for the same
#     reason the real build does it: protoc's output is not ours to lint.

set -uo pipefail

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

BUILD_DIR=${BUILD_DIR:-$ROOT/build}
SVC=$ROOT/plugin/src/Aether/Services
QS=$ROOT/plugin/src/Aether/QuickShare
AA=$ROOT/plugin/src/Aether/AudioAnalysis
GEN=$BUILD_DIR/plugin/src/Aether/Services
QS_GEN=$BUILD_DIR/plugin/src/Aether/QuickShare
AA_GEN=$BUILD_DIR/plugin/src/Aether/AudioAnalysis
FILTER=${1:-}

if [ ! -f "$QS_GEN/ukey.pb.cc" ]; then
    # Passed empty exactly as build.yml does, so a test build never depends on the network
    # or on how the tree is tagged. CMake derives both from the local checkout otherwise.
    echo "building $BUILD_DIR first" >&2
    cmake -B "$BUILD_DIR" -G Ninja -DVERSION= -DGIT_REVISION= >/dev/null 2>&1 || exit 1
    cmake --build "$BUILD_DIR" --target aether-services aether-quickshare aether-audioanalysis >/dev/null 2>&1 || exit 1
fi

# moc output is spread over SEVERAL hashed subdirectories across the split targets --
# resolve each file by name rather than assuming one directory holds them all. Guard on
# the find result, not on a dirname: `dirname ""` is "." and "." is a directory, so a
# missing autogen tree would otherwise sail past the check and fail later at the compile.
AUTOGEN_ROOTS=("$GEN/aether-services_autogen" "$QS_GEN/aether-quickshare_autogen" "$AA_GEN/aether-audioanalysis_autogen")
moc() {
    local f=""
    for r in "${AUTOGEN_ROOTS[@]}"; do
        [ -d "$r" ] || continue
        f=$(find "$r" -name "$1" 2>/dev/null | head -1)
        [ -n "$f" ] && break
    done
    [ -n "$f" ] || { echo "no $1 under autogen roots -- build the tree first" >&2; exit 1; }
    printf '%s' "$f"
}
for r in "${AUTOGEN_ROOTS[@]}"; do
    [ -d "$r" ] || { echo "no moc output under $r -- build the tree first" >&2; exit 1; }
done
# every autogen subdirectory is an include path, since generated headers are spread too
AUTOGEN_INCLUDES=()
for r in "${AUTOGEN_ROOTS[@]}"; do
    while IFS= read -r d; do AUTOGEN_INCLUDES+=(-I"$d"); done < <(find "$r" -type d)
done

QTFLAGS=$(pkg-config --cflags --libs Qt6Core Qt6Qml)
# plugin/include is where upstream now parks util headers (i18n, ringbuffer), next to
# plugin/src. Both are include paths for the standalone test compilation.
COMMON=(-std=c++20 -O1 -mno-direct-extern-access -w -fPIC -I"$SVC" -I"$QS" -I"$AA" -I"$ROOT/plugin/src/Aether" -I"$ROOT/plugin/src" -I"$ROOT/plugin/include" -I"$GEN/include"
        "${AUTOGEN_INCLUDES[@]}")

# name : extra sources : extra pkg-config packages
TESTS=(
    "ukey2-loopback:$QS/QuickShareCrypto.cpp $QS_GEN/securemessage.pb.cc $QS_GEN/ukey.pb.cc:protobuf libcrypto"
    "beat-signal:$AA/beattracker.cpp $AA/audioprovider.cpp $AA/audiocollector.cpp $SVC/service.cpp $(moc moc_beattracker.cpp) $(moc moc_audioprovider.cpp) $(moc moc_audiocollector.cpp) $(moc moc_service.cpp):aubio libpipewire-0.3"
    # mdns-name #includes QuickShareDiscovery.cpp to reach a file-local helper, so the
    # .cpp itself must NOT also be on the command line -- only its moc output.
    "mdns-name:$(moc moc_QuickShareDiscovery.cpp):Qt6DBus Qt6Network"
    # Unique download names: pure path logic, no moc and nothing else needed.
    "download-name:$QS/filepaths.cpp:Qt6Core"
    # Config migration: pure file/JSON logic, no QML and no settings framework.
    "config-migrate:$ROOT/plugin/src/Aether/Config/migrate.cpp:Qt6Core"
    # Directory migration: configDir() copies the legacy caelestia tree to aether once.
    "config-dir:$ROOT/plugin/src/Aether/Config/paths.cpp:Qt6Core"
    # payload-frame also #includes its subject, so QuickShareConnection.cpp is absent here
    # too. It drags in the crypto and six generated protobuf units by reference.
    "payload-frame:$QS/QuickShareCrypto.cpp $QS/filepaths.cpp $(moc moc_QuickShareConnection.cpp) $QS_GEN/device_to_device_messages.pb.cc $QS_GEN/offline_wire_formats.pb.cc $QS_GEN/securegcm.pb.cc $QS_GEN/securemessage.pb.cc $QS_GEN/ukey.pb.cc $QS_GEN/wire_format.pb.cc:protobuf libcrypto Qt6Network"
    "quickshare-state:$QS/QuickShareCrypto.cpp $QS/filepaths.cpp $(moc moc_QuickShareConnection.cpp) $QS_GEN/device_to_device_messages.pb.cc $QS_GEN/offline_wire_formats.pb.cc $QS_GEN/securegcm.pb.cc $QS_GEN/securemessage.pb.cc $QS_GEN/ukey.pb.cc $QS_GEN/wire_format.pb.cc:protobuf libcrypto Qt6Network"
    # The Qt platform theme's two pure decisions: scheme.json to QPalette, and which style
    # name to hand Qt. No moc and no service sources.
    "qt-theme:$ROOT/plugin/src/Aether/QtTheme/aetherpalette.cpp $ROOT/plugin/src/Aether/QtTheme/aetherstyle.cpp:Qt6Gui"
)

rc=0
ran=0
for spec in "${TESTS[@]}"; do
    name=${spec%%:*}
    rest=${spec#*:}
    srcs=${rest%%:*}
    pkgs=${rest#*:}

    [ -n "$FILTER" ] && [[ $name != *"$FILTER"* ]] && continue
    ran=$((ran + 1))

    out=$BUILD_DIR/aether-test-$name
    # shellcheck disable=SC2086,SC2046  # srcs and pkg-config output are flag lists
    if ! g++ "${COMMON[@]}" -o "$out" "$ROOT/tests/$name.cpp" $srcs \
        -I"$GEN" -I"$QS_GEN" -I"$AA_GEN" $QTFLAGS $(pkg-config --cflags --libs $pkgs); then
        echo "  $name: BUILD FAILED"
        rc=1
        continue
    fi

    printf '  %-16s ' "$name"
    if QT_QPA_PLATFORM=offscreen "$out"; then :; else rc=1; fi
done

if [ "$ran" -eq 0 ]; then
    echo "no test matched '$FILTER'" >&2
    exit 1
fi
exit $rc
