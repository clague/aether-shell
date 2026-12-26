pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Aether.Config
import qs.services
import qs.utils
import "workspacerules.js" as WorkspaceRules

Singleton {
    id: root

    // Distribution Strategies:
    // 0: Dedicated blocks per monitor (e.g. 1..10 on Mon 0, 11..20 on Mon 1) [Option A / macOS style]
    // 1: Shared / Dynamic pool (workspaces roam across all monitors)
    // 2: Interleaved (Odd workspaces on Mon 0, Even on Mon 1)
    // 3: Primary display only (Mon 0 has 1..10, secondary displays remain fixed)
    property int strategy: 0

    // Workspaces per display (group size): 10 or 5
    property int workspacesPerDisplay: 10

    // Navigation scope:
    // 0: Stay on current monitor (r±1)
    // 1: Per-monitor open workspaces (m±1)
    // 2: Skip empty workspaces (e±1)
    property int navigationScope: 0

    // Touchpad gestures:
    property bool gestureSwipe: true
    property int gestureFingers: 4

    readonly property string rulesPath: `${Paths.config}/workspaces_rules.lua`
    readonly property string configPath: `${Paths.config}/workspaces.json`

    function setStrategy(val: int): void {
        if (strategy !== val) {
            strategy = val;
            save();
            applyLater.restart();
        }
    }

    function setWorkspacesPerDisplay(val: int): void {
        if (workspacesPerDisplay !== val) {
            workspacesPerDisplay = val;
            GlobalConfig.bar.workspaces.shown = val;
            save();
            applyLater.restart();
        }
    }

    function setNavigationScope(val: int): void {
        if (navigationScope !== val) {
            navigationScope = val;
            save();
            applyLater.restart();
        }
    }

    function setGestureSwipe(val: bool): void {
        if (gestureSwipe !== val) {
            gestureSwipe = val;
            save();
            applyLater.restart();
        }
    }

    function setGestureFingers(val: int): void {
        if (gestureFingers !== val) {
            gestureFingers = val;
            save();
            applyLater.restart();
        }
    }

    function getNextNavTarget(): string {
        switch (navigationScope) {
        case 1:
            return "m+1";
        case 2:
            return "e+1";
        default:
            return "r+1";
        }
    }

    function getPrevNavTarget(): string {
        switch (navigationScope) {
        case 1:
            return "m-1";
        case 2:
            return "e-1";
        default:
            return "r-1";
        }
    }

    function apply(): void {
        if (!Hypr.usingLua)
            return;

        const mons = Hypr.monitors.values;
        if (!mons || mons.length === 0)
            return;

        const result = WorkspaceRules.buildRules(mons, strategy, workspacesPerDisplay, gestureSwipe, gestureFingers);
        if (result.batch.length > 0 && Hypr.extras)
            Hypr.extras.batchMessage(result.batch);

        rulesFile.setText(result.lua);
    }

    function save(): void {
        configFile.setText(JSON.stringify({
            strategy: strategy,
            workspacesPerDisplay: workspacesPerDisplay,
            navigationScope: navigationScope,
            gestureSwipe: gestureSwipe,
            gestureFingers: gestureFingers
        }, null, 2) + "\n");
    }

    Timer {
        id: applyLater

        interval: 350
        onTriggered: root.apply()
    }

    Timer {
        interval: 1200
        running: true
        repeat: false
        onTriggered: root.apply()
    }

    FileView {
        id: configFile

        path: root.configPath
        printErrors: false
        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (data.strategy !== undefined)
                    root.strategy = data.strategy;
                if (data.workspacesPerDisplay !== undefined)
                    root.workspacesPerDisplay = data.workspacesPerDisplay;
                if (data.navigationScope !== undefined)
                    root.navigationScope = data.navigationScope;
                if (data.gestureSwipe !== undefined)
                    root.gestureSwipe = data.gestureSwipe;
                if (data.gestureFingers !== undefined)
                    root.gestureFingers = data.gestureFingers;
            } catch (e) {
                console.warn("[WorkspaceManager] Error parsing workspaces.json:", e);
            }
            applyLater.restart();
        }
        onLoadFailed: applyLater.restart()
    }

    FileView {
        id: rulesFile

        path: root.rulesPath
        printErrors: false
    }

    Connections {
        function onConfigReloaded(): void {
            applyLater.restart();
        }

        target: Hypr
    }
}
