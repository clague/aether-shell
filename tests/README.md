# Tests

Run everything through `tools/verify.sh`, or run one suite from the repo root:

| Command | What it covers |
|---|---|
| `./tests/plugin-test.sh [filter]` | C++ unit tests: UKEY2, QuickShare state and frames, beat tracker, mDNS, download names, config migration, Qt theme |
| `./tests/cli-test.sh` | `bin/aether` commands, scripts, atomic writes, and credentials against throwaway XDG directories |
| `./tests/bt-agent-response.py` | Bluetooth pairing response matching and timeout cancellation over a socketpair |
| `./tests/config-scope-test.sh` | per-monitor config scope, offscreen |
| `./tests/settings-paths.sh` | every settings schema path is referenced by the UI, offscreen |
| `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/ai-endpoints.qml` | AI provider URL, header, model-list and insecure-HTTP rules |
| `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/workspace-rules.qml` | multi-monitor workspace distribution rule generation and navigation targets |
| `QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/wallpaper-pause.qml` | per-monitor workspace wallpaper auto-pause decisions |

`config-scope/` and `config-paths/` are the minimal QML configs those two harnesses boot.
`plugin-test.sh` compiles against `build/`; run `cmake --build build` first.
`tests/presets/` holds the smoke-matrix configs (see its README).
