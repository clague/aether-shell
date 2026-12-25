pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Aether
import qs.utils // qmllint disable unused-imports

QtObject {
    id: root

    property var animations: []
    property bool initialized: false

    property Process reader: Process {
        running: false
        // A shell is needed for the glob, but the directory goes in as $1: the config
        // path contains the user's home, which is not guaranteed to be free of spaces.
        command: ["sh", "-c", 'ls -1 "$1"/animations/*.lua 2>/dev/null || true', "sh", Paths.config]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    let lines = text.trim().split("\n").filter(l => l.length > 0);
                    const result = [];

                    if (lines.length > 0) {
                        result.push({
                            name: "Default (None)",
                            path: "default"
                        });
                    }

                    for (let file of lines) {
                        let parts = file.split("/");
                        let filename = parts[parts.length - 1];
                        let name = filename.replace(/\.lua$/, "");
                        name = name.charAt(0).toUpperCase() + name.slice(1);
                        result.push({
                            name: name,
                            path: file
                        });
                    }

                    root.animations = result;
                    root.initialized = true;
                    root.loaded();
                } catch (e) {
                    console.error("Failed to parse animations: " + e);
                }
            }
        }
    }

    signal loaded

    function loadAnimations() {
        if (initialized && animations.length > 0) {
            return;
        }
        animations = [];
        initialized = false;
        reader.running = true;
    }

    function reload() {
        animations = [];
        initialized = false;
        reader.running = true;
    }

    function applyAnimation(path, list) {
        if (list && list.screenState) {
            list.screenState.launcher = false;
        }

        const userConfig = `${Paths.config}/hypr-user.lua`;
        const existing = CUtils.fileExists(userConfig) ? CUtils.readFile(userConfig) : "";
        let next = existing.split("\n").filter(line => !/dofile\(["']?.*\/animations\/.*\.lua["']?\)/.test(line)).join("\n");
        if (path !== "default") {
            if (next.length > 0 && !next.endsWith("\n"))
                next += "\n";
            const escaped = String(path).replace(/\\/g, "\\\\").replace(/"/g, '\\"');
            next += `dofile("${escaped}")\n`;
        } else if (existing.length > 0 && next.length > 0 && !next.endsWith("\n")) {
            next += "\n";
        }
        CUtils.writeFile(userConfig, next);
        Quickshell.execDetached(["hyprctl", "reload"]);
    }

    function query(searchText) {
        if (!searchText)
            return animations;

        const queryText = searchText.toLowerCase().trim();
        return animations.filter(a => a.name.toLowerCase().includes(queryText));
    }

    Component.onCompleted: loadAnimations()
}
