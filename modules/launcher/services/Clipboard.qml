pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Aether
import Aether.Config

QtObject {
    id: root

    property var items: []
    property var cachedIds: ({})
    property var requestedIds: ({})
    property var pendingIds: []
    property string activeId: ""

    readonly property string imageCacheDir: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/aether/clipboard`

    property Process fetcher: Process {
        running: false
        command: ["cliphist", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const result = [];
                const lines = text.trim().split("\n");

                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i];
                    if (!line)
                        continue;

                    const match = line.match(/^(\d+)\t(.+)/);
                    if (!match)
                        continue;

                    result.push({
                        id: parseInt(match[1]),
                        preview: match[2],
                        isImage: /^\[\[ binary data .*\b(png|jpe?g|webp|gif|bmp)\b/i.test(match[2])
                    });
                }

                root.items = result;
            }
        }
    }

    property Process cacheProc: Process {
        running: false

        onExited: {
            const id = root.activeId;
            root.activeId = "";
            if (id) {
                if (CUtils.fileExists(root.getImagePath(parseInt(id)))) {
                    root.markCached(id);
                } else {
                    const requested = Object.assign({}, root.requestedIds);
                    delete requested[id];
                    root.requestedIds = requested;
                }
            }
            root.startNextCache();
        }
    }

    function release(): void {
        items = [];
        pendingIds = [];
    }

    function reload(): void {
        fetcher.running = true;
    }

    function getSortedItems(): var {
        if (!items.length)
            return [];
        const favClips = new Set((GlobalConfig.launcher.favouriteClips || []).map(String));
        const favs = [];
        const rest = [];
        for (const item of items) {
            if (favClips.has(String(item.id))) {
                favs.push(item);
            } else {
                rest.push(item);
            }
        }
        return [...favs, ...rest];
    }

    function getImagePath(clipId: int): string {
        return imageCacheDir + "/" + clipId + ".png";
    }

    function markCached(id: string): void {
        const next = Object.assign({}, root.cachedIds);
        next[id] = true;
        root.cachedIds = next;
    }

    function startNextCache(): void {
        if (root.pendingIds.length === 0)
            return;
        const id = root.pendingIds.shift();
        root.activeId = id;
        root.cacheProc.command = ["sh", "-c", 'if [ ! -f "$1" ]; then mkdir -p "$2"; if cliphist decode "$3" > "$1.tmp"; then mv -f "$1.tmp" "$1"; else rm -f "$1.tmp"; fi; fi', "sh", root.getImagePath(parseInt(id)), root.imageCacheDir, id];
        root.cacheProc.running = true;
    }

    function ensureImageCached(id: int): void {
        // The delegate asks once when it is built; a file already decoded by an earlier open
        // is reused instead of spawning cliphist again. Decode results are published through
        // cachedIds so the delegate can attach its Image source only once the file exists.
        const key = String(id);
        const imgPath = root.getImagePath(id);
        if (root.requestedIds[key])
            return;
        if (CUtils.fileExists(imgPath)) {
            root.markCached(key);
            return;
        }

        const requested = Object.assign({}, root.requestedIds);
        requested[key] = true;
        root.requestedIds = requested;
        root.pendingIds.push(key);
        if (!root.cacheProc.running)
            root.startNextCache();
    }
}
