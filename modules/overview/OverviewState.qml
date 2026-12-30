pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Aether.I18n
import qs.services

Singleton {
    id: root

    // Shared by the workspace cards and the thumbnail preloader, so both request the
    // same image size from the cache provider.
    readonly property int cardWidth: 600
    readonly property int cardHeight: Math.round(cardWidth * 9 / 16)

    // Tab state: 0 = Workspaces, 1 = Special, 2 = All Windows
    property int activeTab: 0
    property string searchQuery: ""
    property int selectedCardIndex: -1
    property int selectedSpecialIndex: -1
    property int selectedWindowIndex: 0
    property real windowDragOffsetX: 0.5
    property real windowDragOffsetY: 0.5
    property real dragGlobalX: 0
    property real dragGlobalY: 0
    property bool dragHasPosition: false
    // Addresses currently being closed so screencopy previews detach before Hyprland
    // destroys their toplevel handle.
    property var closingAddresses: ({})
    property var _pendingCloseQueue: []

    readonly property list<string> tabNames: [Tr.tr("Workspaces"), Tr.tr("Special"), Tr.tr("All Windows")]

    signal previewRefreshRequested

    function reset(): void {
        searchQuery = "";
        selectedCardIndex = -1;
        selectedSpecialIndex = -1;
        selectedWindowIndex = 0;
        windowDragOffsetX = 0.5;
        windowDragOffsetY = 0.5;
        dragGlobalX = 0;
        dragGlobalY = 0;
        dragHasPosition = false;
    }

    // Normal workspaces sorted by ID: only workspaces with >= 1 window or currently focused
    function getNormalWorkspaces(monitor: HyprlandMonitor): var {
        const monId = monitor?.id ?? -1;
        const focusedId = Hypr.focusedWorkspace?.id ?? -1;

        const list = Hypr.workspaces.values.filter(ws => {
            if (!ws || ws.name.startsWith("special:"))
                return false;
            if (monId >= 0 && ws.monitor && ws.monitor.id !== monId)
                return false;

            const hasWindows = getToplevelsForWorkspace(ws.id).length > 0;
            const isFocused = ws.id === focusedId;

            return hasWindows || isFocused;
        });

        // Ensure currently focused workspace is included if it matches monitor and not special
        if (Hypr.focusedWorkspace && !Hypr.focusedWorkspace.name.startsWith("special:")) {
            const fw = Hypr.focusedWorkspace;
            const fwMonId = fw.monitor?.id ?? -1;
            if (monId < 0 || fwMonId < 0 || fwMonId === monId) {
                if (!list.some(ws => ws.id === fw.id)) {
                    list.push(fw);
                }
            }
        }

        // Sort numerically by ID
        list.sort((a, b) => a.id - b.id);
        return list;
    }

    // Special / scratchpad workspaces with >= 1 window
    function getSpecialWorkspaces(): var {
        const list = Hypr.workspaces.values.filter(ws => {
            if (!ws || !ws.name.startsWith("special:"))
                return false;
            return getToplevelsForWorkspace(ws.id).length > 0;
        });
        list.sort((a, b) => a.name.localeCompare(b.name));
        return list;
    }

    // Get all toplevel windows for a given workspace
    function getToplevelsForWorkspace(wsId: int): var {
        return Hypr.toplevels.values.filter(t => t && t.workspace && t.workspace.id === wsId);
    }

    // Get all toplevel windows across all workspaces, filtered by search query
    function getAllToplevels(query: string): var {
        const q = (query ?? "").trim().toLowerCase();
        return Hypr.toplevels.values.filter(t => {
            if (!t)
                return false;
            if (!q)
                return true;

            const title = (t.title ?? "").toLowerCase();
            const cls = (t.lastIpcObject?.class ?? t.lastIpcObject?.initialClass ?? "").toLowerCase();
            const wsName = (t.workspace?.name ?? "").toLowerCase();

            return title.includes(q) || cls.includes(q) || wsName.includes(q);
        });
    }

    // Focus a workspace and close overview
    function focusWorkspace(wsId: int, callback: var): void {
        if (callback)
            callback();
        Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ workspace = "${wsId}" })` : `workspace ${wsId}`);
    }

    // Toggle/Focus a special workspace
    function toggleSpecialWorkspace(wsName: string, callback: var): void {
        const cleanName = wsName.startsWith("special:") ? wsName.slice("special:".length) : wsName;
        if (callback)
            callback();
        Hypr.dispatch(Hypr.usingLua ? `hl.dsp.workspace.toggle_special("${cleanName}")` : `togglespecialworkspace ${cleanName}`);
    }

    // Focus a specific window
    function focusWindow(toplevel: HyprlandToplevel, callback: var): void {
        if (!toplevel)
            return;
        const rawAddr = toplevel.address ?? "";
        const addr = rawAddr ? (rawAddr.startsWith("0x") ? rawAddr : `0x${rawAddr}`) : "";
        const wsId = toplevel.workspace?.id;
        if (callback)
            callback();
        if (wsId !== undefined && wsId > 0) {
            Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ workspace = "${wsId}" })` : `workspace ${wsId}`);
        }
        if (addr) {
            Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ window = "address:${addr}" })` : `focuswindow address:${addr}`);
        }
    }

    function isWindowClosing(addr: var): bool {
        if (!addr)
            return false;
        return !!closingAddresses[String(addr)];
    }

    function _dispatchCloseAddress(addr: string): void {
        if (!addr)
            return;
        Hypr.dispatch(Hypr.usingLua ? `hl.dsp.window.close({ window = "address:0x${addr}" })` : `closewindow address:0x${addr}`);
    }

    // Close a specific window
    function closeWindow(toplevel: HyprlandToplevel): void {
        if (!toplevel)
            return;
        const addr = toplevel.address;
        if (!addr)
            return;
        const key = String(addr);
        if (closingAddresses[key])
            return;

        const now = Date.now();
        const next = Object.assign({}, closingAddresses);
        next[key] = now;
        closingAddresses = next;

        // Wait ~50ms (~3 frames) so the preview drops its capture context before
        // Hyprland destroys the toplevel handle.
        _pendingCloseQueue = [..._pendingCloseQueue,
            {
                addr: key,
                readyAt: now + 50
            }
        ];
        if (!closeDispatchTimer.running)
            closeDispatchTimer.start();
        if (!closeCleanupTimer.running)
            closeCleanupTimer.start();
    }

    // Move a window to a destination workspace
    function moveWindowToWorkspace(toplevel: HyprlandToplevel, wsId: int): void {
        if (!toplevel)
            return;
        const addr = toplevel.address;
        if (addr) {
            Hypr.dispatch(Hypr.usingLua ? `hl.dsp.window.move({ window = "address:0x${addr}", workspace = "${wsId}", follow = false })` : `movetoworkspacesilent ${wsId},address:0x${addr}`);
        }
    }

    function dropTiledTarget(wsId: int, x: int, y: int, excludeAddress: string): var {
        let best = null;
        let bestDist = Infinity;
        const toplevels = getToplevelsForWorkspace(wsId);
        for (const t of toplevels) {
            if (!t || t.address === excludeAddress)
                continue;
            const ipc = t.lastIpcObject ?? ({});
            if (ipc.floating === true)
                continue;
            const at = ipc.at ?? [];
            const size = ipc.size ?? [];
            if (at.length < 2 || size.length < 2 || size[0] <= 0 || size[1] <= 0)
                continue;
            const cx = at[0] + size[0] / 2;
            const cy = at[1] + size[1] / 2;
            const inside = x >= at[0] && x < at[0] + size[0] && y >= at[1] && y < at[1] + size[1];
            const dx = x - cx;
            const dy = y - cy;
            const d = inside ? -1 : dx * dx + dy * dy;
            if (!best || d < bestDist) {
                best = t;
                bestDist = d;
                if (inside)
                    break;
            }
        }
        if (!best)
            return null;
        const at = best.lastIpcObject?.at ?? [];
        const size = best.lastIpcObject?.size ?? [];
        const side = size[0] > size[1] ? (x < at[0] + size[0] / 2 ? "l" : "r") : (y < at[1] + size[1] / 2 ? "u" : "d");
        return {
            address: best.address,
            side: side
        };
    }

    // Move a window to a destination workspace. Floating windows land at the drop
    // position; tiled windows stay tiled. Across workspaces a tiled window is inserted
    // at the mapped drop point through Hyprland's normal tiling drop path; within the
    // same workspace it swaps with the tiled window under the drop point.
    function moveWindowToWorkspaceAt(toplevel: HyprlandToplevel, wsId: int, x: int, y: int, dropX: int, dropY: int): void {
        if (!toplevel)
            return;
        const addr = toplevel.address;
        if (!addr)
            return;
        const win = `address:0x${addr}`;
        const ipc = toplevel.lastIpcObject ?? ({});
        const floating = ipc.floating === true;
        const sameWorkspace = toplevel.workspace?.id === wsId;
        if (sameWorkspace) {
            if (floating) {
                Hypr.dispatch(Hypr.usingLua ? `hl.dsp.window.move({ x = ${Math.round(x)}, y = ${Math.round(y)}, relative = false, window = "${win}" })` : `movewindowpixel exact ${Math.round(x)} ${Math.round(y)},${win}`);
                return;
            }
            const target = dropTiledTarget(wsId, dropX, dropY, addr);
            if (target) {
                if (Hypr.usingLua) {
                    const swapExpr = `(function() local oldNW = hl.get_config('cursor:no_warps'); if oldNW == nil then oldNW = false end; hl.config({ cursor = { no_warps = true } }); pcall(function() hl.dispatch(hl.dsp.window.swap({ window = '${win}', with = 'address:0x${target.address}' })); end); hl.config({ cursor = { no_warps = oldNW } }); return hl.dsp.no_op() end)()`;
                    Hypr.dispatch(swapExpr);
                } else {
                    Hypr.dispatch(`swapwindow address:0x${target.address}`);
                }
            }
            return;
        }
        if (Hypr.usingLua) {
            if (!floating && wsId > 0) {
                const srcWsId = toplevel.workspace?.id ?? -1;
                const target = dropTiledTarget(wsId, dropX, dropY, addr);
                const targetExpr = target ? `hl.dispatch(hl.dsp.focus({ window = 'address:0x${target.address}' })); hl.dispatch(hl.dsp.layout('preselect ${target.side}')); ` : "";
                const resetPreselect = target ? `hl.dispatch(hl.dsp.layout('preselect x')); ` : "";
                const expr = `(function() local oldNW = hl.get_config('cursor:no_warps'); if oldNW == nil then oldNW = false end; local prevWs = hl.get_active_workspace(); hl.config({ cursor = { no_warps = true } }); pcall(function() hl.dispatch(hl.dsp.focus({ workspace = ${wsId} })); ${targetExpr}hl.dispatch(hl.dsp.window.move({ window = '${win}', workspace = '${wsId}', follow = false })); ${resetPreselect}end); if prevWs then hl.dispatch(hl.dsp.focus({ workspace = prevWs.id })) end; hl.config({ cursor = { no_warps = oldNW } }); return hl.dsp.no_op() end)()`;
                Hypr.dispatch(expr);
                return;
            }
            Hypr.dispatch(`hl.dsp.window.move({ window = "${win}", workspace = "${wsId}", follow = false })`);
            if (floating)
                Hypr.dispatch(`hl.dsp.window.move({ x = ${Math.round(x)}, y = ${Math.round(y)}, relative = false, window = "${win}" })`);
        } else {
            Hypr.dispatch(`movetoworkspacesilent ${wsId},${win}`);
            if (floating)
                Hypr.dispatch(`movewindowpixel exact ${Math.round(x)} ${Math.round(y)},${win}`);
        }
    }

    // Create a new workspace (next highest integer or 1)
    function createNewWorkspace(callback: var): void {
        const normalWs = Hypr.workspaces.values.filter(ws => ws && !ws.name.startsWith("special:"));
        let nextId = 1;
        if (normalWs.length > 0) {
            const maxId = Math.max(...normalWs.map(w => w.id));
            nextId = maxId + 1;
        }
        if (callback)
            callback();
        Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ workspace = "${nextId}" })` : `workspace ${nextId}`);
    }

    Timer {
        id: closeDispatchTimer

        interval: 25
        repeat: true
        onTriggered: {
            const now = Date.now();
            const remaining = [];
            for (const entry of root._pendingCloseQueue) {
                if (now >= entry.readyAt)
                    root._dispatchCloseAddress(entry.addr);
                else
                    remaining.push(entry);
            }
            root._pendingCloseQueue = remaining;
            if (remaining.length === 0)
                stop();
        }
    }

    Timer {
        id: closeCleanupTimer

        interval: 300
        repeat: true
        onTriggered: {
            const keys = Object.keys(root.closingAddresses);
            if (keys.length === 0) {
                stop();
                return;
            }
            const now = Date.now();
            const pendingSet = new Set(root._pendingCloseQueue.map(e => e.addr));
            const liveSet = new Set(Hypr.toplevels.values.filter(t => t && t.address).map(t => String(t.address)));
            const next = {};
            let changed = false;
            for (const k of keys) {
                const ts = root.closingAddresses[k];
                const keep = pendingSet.has(k) || (liveSet.has(k) && (now - ts < 1500));
                if (keep)
                    next[k] = ts;
                else
                    changed = true;
            }
            if (changed)
                root.closingAddresses = next;
            if (Object.keys(next).length === 0)
                stop();
        }
    }
}
