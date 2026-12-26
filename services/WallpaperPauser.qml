pragma Singleton

import QtQuick
import QtCore
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.UPower
import Aether.Config
import Aether.Services
import qs.services
import qs.utils
import "wallpaperpause.js" as WallpaperPause

Singleton {
    id: root

    property bool manualPause: false
    property bool pauseOnBattery: false
    property bool pauseOnWindowOverlap: true
    property string hwDecoder: "none"

    property bool paused: false
    // Per-monitor pause state, keyed by ShellScreen name.
    property var pausedScreens: ({})
    property bool _loaded: false

    property string pauseReason: "None"

    function recalculate() {
        let globalReason = "";
        let reason = "None";

        // Rule #0 — Manual / Config Pause
        if (GlobalConfig.background.videoWallpaperPaused || manualPause)
            globalReason = "Manual / Config Pause";
        else if (SessionManager.locked)
            globalReason = "Session locked";
        else if (pauseOnBattery && UPower.onBattery)
            globalReason = "Battery";

        const next = {};
        let anyPaused = false;
        for (const monitor of Hypr.monitors.values) {
            const ws = monitor?.activeWorkspace;
            const special = Hypr.specialWorkspaceFor(monitor);
            const monitorReason = globalReason || WallpaperPause.reasonForMonitor(ws?.toplevels?.values ?? [], special?.toplevels?.values ?? [], pauseOnWindowOverlap, Hypr.hasFullscreenWindow(monitor));
            if (monitor && monitor.name) {
                next[monitor.name] = monitorReason !== "";
                if (monitorReason !== "") {
                    anyPaused = true;
                    if (reason === "None")
                        reason = monitorReason;
                }
            }
        }
        pausedScreens = next;
        paused = anyPaused;
        root.pauseReason = reason;
    }

    onManualPauseChanged: {
        recalculate();
    }

    onPauseOnBatteryChanged: {
        recalculate();
    }

    onPauseOnWindowOverlapChanged: {
        recalculate();
    }

    onHwDecoderChanged: {
        // We still need to sync this to a text file because the python CLI needs to read it
        // BEFORE the Qt application starts in order to inject the environment variables.
        if (root._loaded) {
            // $1 is the decoder name, which comes from config. $HOME replaces ~ because ~
            // does not expand inside the quoted redirect target.
            saveHwDecoderProcess.command = ["sh", "-c", 'printf "%s\\n" "$1" > "$HOME/.cache/aether/hwDecoder.txt" && nohup sh -c "sleep 0.5 && aether shell -d" >/dev/null 2>&1 & aether shell -k', "sh", root.hwDecoder];
            saveHwDecoderProcess.running = true;
        }
    }

    Component.onCompleted: {
        root._loaded = true;
        recalculate();
    }

    Settings {
        id: pauserSettings

        property alias manualPause: root.manualPause

        property alias pauseOnBattery: root.pauseOnBattery

        property alias pauseOnWindowOverlap: root.pauseOnWindowOverlap

        property alias hwDecoder: root.hwDecoder

        location: `${Paths.state}/wallpaper/pauser.ini`
        category: "WallpaperPauser"
    }

    Process {
        id: saveHwDecoderProcess
    }

    Connections {
        function onFocusedWorkspaceChanged() {
            root.recalculate();
        }

        function onFocusedMonitorChanged() {
            root.recalculate();
        }

        function onRawEvent(event) {
            const n = event.name;
            if (n.startsWith("workspace") || n.startsWith("activewindow") || n.startsWith("createworkspace") || n.startsWith("destroyworkspace") || ["fullscreen", "changefloatingmode", "minimize", "movewindow", "openwindow", "closewindow", "moveworkspace", "focusedmon"].includes(n)) {
                recalcTimer.restart();
            }
        }

        target: Hyprland
    }

    Connections {
        function onOnBatteryChanged() {
            recalcTimer.restart();
        }

        target: UPower
    }

    Connections {
        function onLockedChanged() {
            recalcTimer.restart();
        }

        target: SessionManager
    }

    Timer {
        id: recalcTimer

        interval: 50
        onTriggered: root.recalculate()
    }

    // Startup timer to ensure we catch the asynchronously loaded Hyprland and Quickshell state
    Timer {
        id: startupTimer

        property int attempts: 0

        interval: 1000
        repeat: true
        running: true

        onTriggered: {
            root.recalculate();
            attempts++;
            if (attempts >= 5) {
                running = false;
            }
        }
    }
}
