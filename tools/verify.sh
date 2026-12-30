#!/usr/bin/env bash
# Run every gate CI runs, in the cheap-first order, and say GREEN or RED once at the end.
#
#   ./tools/verify.sh              # everything
#   ./tools/verify.sh --quick      # skip the two -Werror builds and the smoke matrix
#   ./tools/verify.sh --no-smoke   # everything except the compositor runs
#
# Env:
#   BUILD_DIR   default ./build       the normal build, and what the smoke matrix boots
#   WORK_DIR    default ./.verify     scratch build dirs for the compiler-specific legs
#
# This exists because the steps live in four workflows and a skill, and assembling them by
# hand is how two of them went unrun for a whole phase (T19). Three details it encodes:
#
#   * A build directory belongs to one compiler. Reconfiguring an existing one for another
#     keeps the first one's interface flags -- a clang configure over a gcc cache produced
#     `unknown argument: -mno-direct-extern-access` on 126 of 127 files.
#   * clang-tidy's build directory must be named exactly "build" (nested is fine). TWO
#     filters act on it and they want different things. .clang-tidy excludes generated
#     *headers* with ExcludeHeaderFilterRegex 'build/.*', which is unanchored, so a
#     "tidy-build" satisfies it. CI's -source-filter '^(?!.*/build/)' excludes generated
#     *sources* and needs a literal "/build/" path component, which "tidy-build" does not
#     contain. Satisfy only the first and Qt's own generated .cpp -- mocs_compilation,
#     qmltyperegistrations, qrc_qmake_* -- are linted as project sources: measured, 316
#     diagnostics from "tidy-build" and 0 from "build", same tree, same command.
#   * Every numeric gate goes through `count`, which sets the failure flag. A gate that
#     prints a number without failing on it is not a gate (T23).

set -uo pipefail

ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

BUILD_DIR=${BUILD_DIR:-$ROOT/build}
WORK_DIR=${WORK_DIR:-$ROOT/.verify}
QUICK=0
SMOKE=1

for arg in "$@"; do
    case $arg in
        --quick)    QUICK=1; SMOKE=0 ;;
        --no-smoke) SMOKE=0 ;;
        -h|--help)  sed -n '2,26p' "$0"; exit 0 ;;
        *)          echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

fail=0
step() { printf '\n\033[1m===== %s =====\033[0m\n' "$1"; }
count() { echo "$2: $1"; [ "$1" -eq 0 ] || fail=1; }
run_check() {
    local out rc
    out=$("$@" 2>&1)
    rc=$?
    printf '%s\n' "$out" | tail -1
    [ "$rc" -eq 0 ] || fail=1
}

# Passed empty exactly as build.yml does, so the gate never depends on the network or on how
# the tree is tagged. CMake derives both from the local checkout otherwise (T34).
cfg=(-G Ninja -DVERSION= -DGIT_REVISION=)

step "build"
cmake -B "$BUILD_DIR" "${cfg[@]}" -DCMAKE_EXPORT_COMPILE_COMMANDS=ON >/dev/null || fail=1
cmake --build "$BUILD_DIR" 2>&1 | tail -1

step "qmlformat"
n=0
# Generated files are exempt: scripts/gen-nexus-search-index.py owns their exact bytes and
# its --check mode verifies them, so reformatting here would only fight the generator.
GEN='modules/nexus/SearchIndex.qml'
for f in $(git ls-files '*.qml'); do
    [ "$f" = "$GEN" ] && continue
    /usr/lib/qt6/bin/qmlformat "$f" | diff -q "$f" - >/dev/null 2>&1 || { echo "  DRIFT $f"; n=$((n + 1)); }
done
count "$n" drift

step "clang-format"
count "$(git ls-files '*.cpp' '*.hpp' | xargs clang-format --dry-run --Werror 2>&1 | grep -c 'error:')" drift

step "conventions"
conv=$(python3 scripts/qml-lint-conventions.py 2>&1)
echo "$conv" | tail -1
echo "$conv" | grep -q 'No violations found' || fail=1

step "qmllint self-test"
run_check ./tools/qml-lint.sh --self-test

step "qmllint"
./tools/qml-lint.sh >/dev/null 2>&1 && echo clean || { echo FAILED; fail=1; }

# The four checks below cover bug classes every other gate is blind to. Each needs no build.
step "dead-signals self-test"; run_check ./tools/dead-signals.py --self-test
step "dead signals";  run_check ./tools/dead-signals.py
step "dead-qml self-test"; run_check ./tools/dead-qml.py --self-test
step "dead qml";      run_check ./tools/dead-qml.py
step "shell-safety self-test"; run_check ./tools/shell-safety.py --self-test
step "shell safety";  run_check ./tools/shell-safety.py
step "dead-config self-test"; run_check ./tools/dead-config.py --self-test
step "dead config";   run_check ./tools/dead-config.py
step "cli deps self-test"; run_check ./tools/cli-deps.py --self-test
# The in-tree command surface replaced caelestia-cli; a stray argv would keep the old dependency
# alive on exactly the machines that have the package installed.
step "cli deps";      run_check ./tools/cli-deps.py
step "cli tests";     run_check ./tests/cli-test.sh
step "bt-agent response test"
run_check python3 tests/bt-agent-response.py
step "ai endpoints"
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/ai-endpoints.qml >/dev/null 2>&1 && echo clean || { echo FAILED; fail=1; }
step "hypr-vars parser"
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/hypr-vars.qml >/dev/null 2>&1 && echo clean || { echo FAILED; fail=1; }
step "workspace rules"
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/workspace-rules.qml >/dev/null 2>&1 && echo clean || { echo FAILED; fail=1; }
step "wallpaper pause"
QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/wallpaper-pause.qml >/dev/null 2>&1 && echo clean || { echo FAILED; fail=1; }
step "clipboard helper"
PYTHONDONTWRITEBYTECODE=1 run_check python3 modules/clipboard/clipboard-helper.py --self-test
step "singleton self-test"
run_check ./tools/singleton-members.py --self-test
step "singletons";    run_check ./tools/singleton-members.py
step "i18n self-test"
run_check ./tools/i18n-check.py --self-test
# A string with no catalog entry renders as English in a Chinese UI and nothing else notices.
step "i18n";          run_check ./tools/i18n-check.py
# The Nexus search index is generated from page labels; a stale copy silently drops rows from
# search. The generator owns the file, so this compares instead of reformatting.
step "search index"
python3 scripts/gen-nexus-search-index.py --check && echo clean || fail=1
step "subpage index self-test"
run_check ./tools/subpage-index.py --self-test
# A row that opens the wrong sub-page compiles, lints and renders; only this compares the
# index it pushes with the page it names.
step "subpage index";  run_check ./tools/subpage-index.py
step "config scope";  run_check ./tests/config-scope-test.sh
step "settings paths"; run_check ./tests/settings-paths.sh
step "index modes";   ./tools/check-index-modes.sh || fail=1

step "plugin tests"
./tests/plugin-test.sh || fail=1

if [ "$QUICK" = 0 ]; then
    step "clang-tidy"
    cmake -B "$WORK_DIR/build" "${cfg[@]}" -DCMAKE_CXX_COMPILER=clang++ \
        -DCMAKE_EXPORT_COMPILE_COMMANDS=ON -DCMAKE_DISABLE_PRECOMPILE_HEADERS=ON >/dev/null || fail=1
    cmake --build "$WORK_DIR/build" >/dev/null 2>&1     # generates the .pb.h files
    count "$(run-clang-tidy -p "$WORK_DIR/build" -quiet -j "$(nproc)" -warnings-as-errors='*' \
        -source-filter='^(?!.*/build/).*\.cpp$' 2>&1 | grep -cE 'error:|warning:')" diagnostics

    # Not redundant with the build above, and not with each other: every clazy finding is
    # invisible to gcc, and clang stops at -ferror-limit=20, so re-run until a *clean* run.
    for cc in g++ clazy; do
        step "$cc -Werror"
        # clazy is an out-of-tree clang plugin and is not packaged everywhere. CI installs
        # it, so a missing local copy is reported rather than counted as a pass or a
        # failure; the gate must not silently claim coverage it did not have.
        if ! command -v "$cc" >/dev/null; then
            echo "skipped: $cc not installed (CI runs this leg)"
            continue
        fi
        cmake -B "$WORK_DIR/$cc-build" "${cfg[@]}" -DCMAKE_CXX_COMPILER="$cc" \
            -DCMAKE_CXX_FLAGS=-Werror >/dev/null || fail=1
        count "$(cmake --build "$WORK_DIR/$cc-build" -- -k 0 2>&1 | grep -cE 'error:|warning:')" diagnostics
    done
fi

if [ "$SMOKE" = 1 ]; then
    step "smoke self-test"
    ./tools/smoke-matrix.sh --self-test 2>&1 | tail -1
    [ "${PIPESTATUS[0]}" -eq 0 ] || fail=1

    step "smoke matrix"
    # Keep the whole run. `tail -3` showed only the verdict, so a failure said
    # "1/14 run(s) failed" and nothing about which one -- twice in one day, and
    # both times the answer needed a separate re-run to recover.
    smoke_log=$(mktemp)
    ./tools/smoke-matrix.sh --hypr both > "$smoke_log" 2>&1
    smoke_rc=$?
    if [ "$smoke_rc" -eq 0 ]; then
        tail -3 "$smoke_log"
        rm -f "$smoke_log"
    else
        # Everything, not a filtered view of it. The harness already caps what it
        # prints per run, and the useful part of an IPC failure is the error text,
        # which matches none of the obvious patterns -- a grep here would rebuild
        # the same blind spot `tail -3` had.
        cat "$smoke_log"
        echo "  (full smoke output kept at $smoke_log)"
        fail=1
    fi
fi

if [ "$fail" -eq 0 ]; then
    printf '\n\033[1;32m===== GREEN =====\033[0m\n'
else
    printf '\n\033[1;31m===== RED =====\033[0m\n'
fi
exit $fail
