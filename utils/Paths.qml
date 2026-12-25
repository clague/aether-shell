pragma Singleton

import QtQuick
import Quickshell
import Aether
import Aether.Config

Singleton {
    id: root

    readonly property string home: Quickshell.env("HOME")
    readonly property string pictures: Quickshell.env("XDG_PICTURES_DIR") || `${home}/Pictures`
    readonly property string videos: Quickshell.env("XDG_VIDEOS_DIR") || `${home}/Videos`

    readonly property string data: `${Quickshell.env("XDG_DATA_HOME") || `${home}/.local/share`}/aether`

    readonly property string themes: `${data}/themes`
    readonly property string state: `${Quickshell.env("XDG_STATE_HOME") || `${home}/.local/state`}/aether`
    readonly property string cache: `${Quickshell.env("XDG_CACHE_HOME") || `${home}/.cache`}/aether`
    readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || `${home}/.config`
    readonly property string config: `${configHome}/aether`

    readonly property string imagecache: `${cache}/imagecache`
    readonly property string notifimagecache: `${imagecache}/notifs`
    readonly property string wallsdir: Quickshell.env("AETHER_WALLPAPERS_DIR") || Quickshell.env("CAELESTIA_WALLPAPERS_DIR") || absolutePath(GlobalConfig.paths.wallpaperDir)
    readonly property string recsdir: Quickshell.env("AETHER_RECORDINGS_DIR") || Quickshell.env("CAELESTIA_RECORDINGS_DIR") || `${videos}/Recordings`
    readonly property string libdir: Quickshell.env("AETHER_LIB_DIR") || Quickshell.env("CAELESTIA_LIB_DIR") || "/usr/lib/aether"

    function toLocalFile(path: url): string {
        if (!path)
            return "";
        const str = path.toString();
        if (str.startsWith("root:"))
            return Quickshell.shellPath(str.replace(/^root:\/*/, ""));
        path = Qt.resolvedUrl(path);
        return path.toString() ? CUtils.toLocalFile(path) : "";
    }

    function absolutePath(path: string): string {
        if (!path)
            return "";
        return toLocalFile(path.replace(/~|(\$({?)HOME(}?))+/, home).replace(/^root:/, Quickshell.shellDir + "/"));
    }

    function shortenHome(path: string): string {
        return path ? path.replace(home, "~") : "";
    }
}
