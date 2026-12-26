pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Aether
import Aether.I18n
import Aether.Services
import qs.components.misc

Singleton {
    id: root

    readonly property var toplevels: Hyprland.toplevels
    readonly property var workspaces: Hyprland.workspaces
    readonly property var monitors: Hyprland.monitors
    readonly property bool usingLua: Hyprland.usingLua

    // Whether the Hyprland config directory (XDG_CONFIG_HOME/hypr, ~/.config/hypr by
    // default) is the config this repository ships. The Nexus pages write hypr-vars.lua,
    // and only that hyprland.lua reads it, so they do nothing without it.
    readonly property string configPath: `${Quickshell.env("XDG_CONFIG_HOME") || `${Quickshell.env("HOME")}/.config`}/hypr/hyprland.lua`
    property bool configInstalled: false

    readonly property HyprlandWorkspace focusedWorkspace: Hyprland.focusedWorkspace
    readonly property HyprlandMonitor focusedMonitor: Hyprland.focusedMonitor
    readonly property int activeWsNumber: Math.max(0, Number(focusedWorkspace?.address) || 0)
    readonly property int activeWsId: activeWsNumber || 1
    readonly property HyprlandWorkspace focusedSpecialWorkspace: specialWorkspaceFor(focusedMonitor)
    readonly property HyprlandToplevel activeToplevel: {
        const t = Hyprland.activeToplevel;
        return isSpecialWorkspace(t?.workspace ?? null) || (focusedWorkspace?.toplevels?.values?.length ?? 0) > 0 ? t : null; // qmllint disable redundant-optional-chaining
    }

    readonly property HyprKeyboard keyboard: extras?.devices?.keyboards?.find(kb => kb.main) ?? null // qmllint disable redundant-optional-chaining
    readonly property bool capsLock: keyboard?.capsLock ?? false
    readonly property bool numLock: keyboard?.numLock ?? false
    readonly property string defaultKbLayout: keyboard?.layout?.split(",")?.[0] ?? "??" // qmllint disable redundant-optional-chaining
    readonly property string kbLayoutFull: keyboard?.activeKeymap ?? Tr.trCtx("Unknown", "keyboard layout")
    readonly property string kbLayout: kbMap.get(kbLayoutFull) ?? "??"
    readonly property var kbMap: new Map()

    readonly property alias extras: extras
    readonly property alias options: extras.options
    readonly property alias devices: extras.devices

    property HyprlandWorkspace lastSpecialWorkspace
    property bool _pendingToplevelRefresh: false
    property bool _pendingWorkspaceRefresh: false
    property bool _pendingMonitorRefresh: false
    property bool _checkingIncompleteToplevels: false
    property int _incompleteToplevelRetries: 0

    signal configReloaded

    function scheduleTrailingRefresh(toplevels: bool, workspaces: bool, monitors: bool): void {
        if (toplevels)
            _pendingToplevelRefresh = true;
        if (workspaces)
            _pendingWorkspaceRefresh = true;
        if (monitors)
            _pendingMonitorRefresh = true;
        _checkingIncompleteToplevels = false;
        _incompleteToplevelRetries = 0;
        trailingRefreshTimer.interval = 80;
        trailingRefreshTimer.restart();
    }

    function dispatch(request: string): void {
        Hyprland.dispatch(request);
    }

    function workspaceByAddress(ws: string): HyprlandWorkspace {
        return ws ? workspaces.values.find(w => w.address === ws) ?? null : null;
    }

    function isSpecialWorkspace(ws: HyprlandWorkspace): bool {
        return ws?.lastIpcObject?.type === "special" || (ws?.name?.startsWith("special:") ?? false);
    }

    function specialWorkspaceFor(mon: HyprlandMonitor): HyprlandWorkspace {
        const special = mon?.lastIpcObject?.specialWorkspace;
        return workspaceByAddress(special?.address || special?.name || "");
    }

    function hasFullscreenWindowOnWs(ws: HyprlandWorkspace): bool {
        return ws?.toplevels.values.some(t => (t?.lastIpcObject?.fullscreen ?? 0) > 1) ?? false; // qmllint disable redundant-optional-chaining
    }

    function hasFullscreenWindow(mon: HyprlandMonitor): bool {
        const special = specialWorkspaceFor(mon);
        return special ? hasFullscreenWindowOnWs(special) : hasFullscreenWindowOnWs(mon?.activeWorkspace);
    }

    // Defensive escaping since Hyprland doesn't perform sanitization
    function luaString(value: string): string {
        return '"' + value.replace(/[\x00-\x1f\\"]/g, c => "\\" + c.charCodeAt(0).toString().padStart(3, "0")) + '"';
    }

    function focusWorkspace(ws: var): void {
        dispatch(usingLua ? `hl.dsp.focus({ workspace = ${luaString(String(ws))} })` : `workspace ${ws}`);
    }

    function toggleSpecial(name: string): void {
        const special = trimWsName(name);
        dispatch(usingLua ? `hl.dsp.workspace.toggle_special(${luaString(special)})` : `togglespecialworkspace ${special}`);
    }

    function cycleSpecialWorkspace(direction: string): void {
        const openSpecials = workspaces.values.filter(w => isSpecialWorkspace(w) && w.lastIpcObject.windows > 0);

        if (openSpecials.length === 0)
            return;

        const activeSpecial = focusedSpecialWorkspace?.address;

        if (!activeSpecial) {
            if (lastSpecialWorkspace && lastSpecialWorkspace.lastIpcObject.windows > 0) {
                focusWorkspace(lastSpecialWorkspace.name);
                return;
            }

            focusWorkspace(openSpecials[0].name);
            return;
        }

        const currentIndex = openSpecials.findIndex(w => w.address === activeSpecial);
        let nextIndex = 0;

        if (currentIndex !== -1) {
            if (direction === "next")
                nextIndex = (currentIndex + 1) % openSpecials.length;
            else
                nextIndex = (currentIndex - 1 + openSpecials.length) % openSpecials.length;
        }

        focusWorkspace(openSpecials[nextIndex].name);
    }

    function monitorNames(): list<string> {
        return monitors.values.map(e => e.name);
    }

    function monitorFor(screen: ShellScreen): HyprlandMonitor {
        return Hyprland.monitorFor(screen);
    }

    function trimWsName(name: string): string {
        return name.startsWith("special:") ? name.slice("special:".length) : name;
    }

    function toplevelsForWs(ws: var, ignoredTags = []): list<HyprlandToplevel> {
        const key = String(ws ?? "");
        if (!key)
            return [];
        return toplevels.values.filter(t => {
            const workspace = t.workspace;
            return workspace && (workspace.address === key || workspace.id === ws) && !isToplevelIgnored(t, ignoredTags);
        });
    }

    function isToplevelIgnored(toplevel: HyprlandToplevel, ignoredTags = []): bool {
        const ipc = toplevel?.lastIpcObject;
        if (!ipc?.class || !ipc.mapped)
            return true;

        return ipc.tags?.some(tag => ignoredTags.includes(tag.replace(/\*$/, ""))) ?? false;
    }

    function reloadDynamicConfs(): void {
        if (usingLua) {
            const keys = ["Caps_Lock", "Num_Lock", "code:66"];
            const flags = "{ locked = true, non_consuming = true, ignore_mods = true, release = true, transparent = true, submap_universal = true }";
            extras.batchMessage(keys.map(key => `eval hl.bind(${luaString(key)}, hl.dsp.global("aether:refreshDevices"), ${flags})`));
        } else {
            extras.batchMessage(["keyword bindlni ,Caps_Lock,global,aether:refreshDevices", "keyword bindlni ,Num_Lock,global,aether:refreshDevices", "keyword bindlni ,code:66,global,aether:refreshDevices"]);
        }
    }

    onFocusedSpecialWorkspaceChanged: {
        if (focusedSpecialWorkspace)
            lastSpecialWorkspace = focusedSpecialWorkspace;
    }
    onUsingLuaChanged: reloadDynamicConfs()
    Component.onCompleted: reloadDynamicConfs()

    Timer {
        id: trailingRefreshTimer

        interval: 80
        repeat: false
        onTriggered: {
            if (root._checkingIncompleteToplevels) {
                root._checkingIncompleteToplevels = false;
                if (!root.toplevels.values.some(t => !t.lastIpcObject?.address)) {
                    root._incompleteToplevelRetries = 0;
                    return;
                }
                if (root._incompleteToplevelRetries < 4) {
                    root._incompleteToplevelRetries++;
                    Hyprland.refreshToplevels();
                    root._checkingIncompleteToplevels = true;
                    interval = 150;
                    restart();
                } else {
                    root._incompleteToplevelRetries = 0;
                }
                return;
            }

            const refreshedToplevels = root._pendingToplevelRefresh;
            if (refreshedToplevels) {
                root._pendingToplevelRefresh = false;
                Hyprland.refreshToplevels();
            }
            if (root._pendingWorkspaceRefresh) {
                root._pendingWorkspaceRefresh = false;
                Hyprland.refreshWorkspaces();
            }
            if (root._pendingMonitorRefresh) {
                root._pendingMonitorRefresh = false;
                Hyprland.refreshMonitors();
            }

            if (refreshedToplevels && root.toplevels.values.some(t => !t.lastIpcObject?.address)) {
                root._checkingIncompleteToplevels = true;
                interval = 150;
                restart();
            }
        }
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            const n = event.name;
            if (n.endsWith("v2"))
                return;

            if (n === "configreloaded") {
                root.configReloaded();
                root.reloadDynamicConfs();
            } else if (["workspace", "moveworkspace", "activespecial", "focusedmon"].includes(n)) {
                Hyprland.refreshWorkspaces();
                Hyprland.refreshMonitors();
                root.scheduleTrailingRefresh(false, true, true);
            } else if (["openwindow", "closewindow", "movewindow"].includes(n)) {
                Hyprland.refreshToplevels();
                Hyprland.refreshWorkspaces();
                root.scheduleTrailingRefresh(true, true, false);
            } else if (n === "windowtitle") {
                // windowtitle often arrives before openwindow; deferring avoids an in-flight
                // j/clients request swallowing openwindow's refreshToplevels() call.
                root.scheduleTrailingRefresh(true, false, false);
            } else if (n.includes("mon")) {
                Hyprland.refreshMonitors();
                root.scheduleTrailingRefresh(false, false, true);
            } else if (n.includes("workspace")) {
                Hyprland.refreshWorkspaces();
                root.scheduleTrailingRefresh(false, true, false);
            } else if (n.includes("window") || n.includes("group") || ["pin", "fullscreen", "changefloatingmode", "minimize"].includes(n)) {
                Hyprland.refreshToplevels();
                root.scheduleTrailingRefresh(true, false, false);
            }
        }

        target: Hyprland
    }

    FileView {
        id: kbLayoutFile

        path: Quickshell.env("AETHER_XKB_RULES_PATH") || Quickshell.env("CAELESTIA_XKB_RULES_PATH") || "/usr/share/X11/xkb/rules/base.lst"
        onLoaded: {
            const layoutMatch = text().match(/! layout\n([\s\S]*?)\n\n/);
            if (layoutMatch) {
                const lines = layoutMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-z]{2,})\s+([a-zA-Z() ]+)$/);
                    if (match)
                        root.kbMap.set(match[2], match[1]);
                }
            }

            const variantMatch = text().match(/! variant\n([\s\S]*?)\n\n/);
            if (variantMatch) {
                const lines = variantMatch[1].split("\n");
                for (const line of lines) {
                    if (!line.trim() || line.trim().startsWith("!"))
                        continue;

                    const match = line.match(/^\s*([a-zA-Z0-9_-]+)\s+([a-z]{2,}): (.+)$/);
                    if (match)
                        root.kbMap.set(match[3], match[2]);
                }
            }
        }
    }

    IpcHandler {
        function refreshDevices(): void {
            extras.refreshDevices();
        }

        function cycleSpecialWorkspace(direction: string): void {
            root.cycleSpecialWorkspace(direction);
        }

        function listSpecialWorkspaces(): string {
            return root.workspaces.values.filter(w => root.isSpecialWorkspace(w) && w.lastIpcObject.windows > 0).map(w => w.name).join("\n");
        }

        target: "hypr"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "refreshDevices"
        description: "Reload devices"
        onPressed: extras.refreshDevices()
        onReleased: extras.refreshDevices()
    }

    HyprExtras {
        id: extras

        usingLua: Hyprland.usingLua
    }

    // Watched rather than read once, so installing the config from another terminal clears the
    // warning in Nexus without a restart.
    FileView {
        path: root.configPath
        watchChanges: true
        onLoaded: root.configInstalled = CUtils.readFile(root.configPath).includes("hypr-vars")
        onFileChanged: root.configInstalled = CUtils.fileExists(root.configPath) && CUtils.readFile(root.configPath).includes("hypr-vars")
    }
}
