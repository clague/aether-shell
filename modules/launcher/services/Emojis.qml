pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Aether.Config
import qs.utils // qmllint disable unused-imports

QtObject {
    id: root

    property var items: []
    property var frequencies: ({})
    property bool _loaded: false

    property Process reader: Process {
        running: false
        command: ["cat", Quickshell.shellPath("cli/aether_cli/data/emojis.txt")]
        stdout: StdioCollector {
            onStreamFinished: {
                const result = [];
                const lines = text.trim().split("\n");

                for (let i = 0; i < lines.length; i++) {
                    const line = lines[i];
                    if (!line)
                        continue;

                    const spaceIdx = line.indexOf(" ");
                    if (spaceIdx < 0)
                        continue;

                    const name = line.substring(spaceIdx + 1).trim();
                    result.push({
                        id: result.length,
                        char: line.substring(0, spaceIdx),
                        name: name,
                        lower: name.toLowerCase()
                    });
                }

                root.items = result;
                root._loaded = true;
            }
        }
    }

    property Process freqReader: Process {
        running: false
        command: ["test", "-f", Paths.config + "emoji-frequencies.json", "&&", "cat", Paths.config + "emoji-frequencies.json", "||", "echo", "{}"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    root.frequencies = JSON.parse(text) || {};
                } catch (e) {
                    root.frequencies = {};
                }
            }
        }
    }

    property Process freqWriter: Process {
        running: false
    }

    function reload(): void {
        if (_loaded)
            return;
        reader.running = true;
        loadFrequencies();
    }

    function loadFrequencies(): void {
        freqReader.running = true;
    }

    function saveFrequencies(): void {
        freqWriter.command = ["sh", "-c", 'printf "%s" "$1" > "$2"', "sh", JSON.stringify(frequencies), Paths.config + "emoji-frequencies.json"];
        freqWriter.running = true;
    }

    function recordUsage(char: string): void {
        frequencies[char] = (frequencies[char] || 0) + 1;
        saveFrequencies();
    }

    function search(query: string): var {
        const needle = query.toLowerCase();
        if (!needle)
            return getSortedItems();
        const result = [];
        for (let i = 0; i < items.length; i++) {
            const item = items[i];
            if (item.lower.includes(needle)) {
                result.push(item);
                // A single letter matches most of the table; the hidden tail is not useful
                // and rebuilding a 10k-row model is what made the picker stall while typing.
                if (result.length >= 100)
                    break;
            }
        }
        return result;
    }

    function getSortedItems(): var {
        if (!items.length)
            return [];
        const favEmojis = GlobalConfig.launcher.favouriteEmojis || [];
        const favSet = new Set(favEmojis);
        const used = Object.keys(frequencies || {}).length > 0;
        if (!favEmojis.length && !used)
            return items;
        const favourites = [];
        const frequent = [];
        const rest = [];
        for (const item of items) {
            if (favSet.has(item.char))
                favourites.push(item);
            else if ((frequencies[item.char] || 0) > 0)
                frequent.push(item);
            else
                rest.push(item);
        }
        frequent.sort((a, b) => (frequencies[b.char] || 0) - (frequencies[a.char] || 0));
        return [...favourites, ...frequent, ...rest];
    }
}
