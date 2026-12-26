pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import qs.utils

Singleton {
    id: root

    property bool showInstructions: true
    property bool autoClearSearch: true
    property bool autoFocusSearch: true
    property int maxHistory: 1000
    property int imageCardHeight: 116

    readonly property string thumbDir: `${Paths.cache}/clipboard/thumbs`

    signal historyCleared

    function save(): void {
        settingsFile.setText(JSON.stringify({
            showInstructions: root.showInstructions,
            autoClearSearch: root.autoClearSearch,
            autoFocusSearch: root.autoFocusSearch,
            maxHistory: root.maxHistory,
            imageCardHeight: root.imageCardHeight
        }, null, 2));
    }

    function clearCache(): void {
        clearCacheProc.running = true;
    }

    function wipeHistory(): void {
        wipeHistoryProc.running = true;
    }

    FileView {
        id: settingsFile

        path: `${Paths.state}/clipboard-settings.json`
        printErrors: false

        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (typeof data.showInstructions === "boolean")
                    root.showInstructions = data.showInstructions;
                if (typeof data.autoClearSearch === "boolean")
                    root.autoClearSearch = data.autoClearSearch;
                if (typeof data.autoFocusSearch === "boolean")
                    root.autoFocusSearch = data.autoFocusSearch;
                if (typeof data.maxHistory === "number")
                    root.maxHistory = Math.max(20, Math.min(1000, Math.round(data.maxHistory)));
                if (typeof data.imageCardHeight === "number")
                    root.imageCardHeight = Math.max(80, Math.min(240, Math.round(data.imageCardHeight)));
            } catch (e) {
                console.warn("[clipboard] could not read clipboard-settings.json:", e);
            }
        }
    }

    Process {
        id: clearCacheProc

        command: ["rm", "-rf", root.thumbDir]
    }

    Process {
        id: wipeHistoryProc

        command: ["cliphist", "wipe"]

        onExited: {
            clearCacheProc.running = true;
            root.historyCleared();
        }
    }
}
