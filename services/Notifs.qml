pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Services.SystemTray
import Aether
import Aether.Config
import Aether.I18n
import Aether.State
import qs.components.misc
import qs.services
import qs.utils

Singleton {
    id: root

    property list<NotifData> list: []
    readonly property bool dnd: PersistentState.doNotDisturb
    // The state file and its images otherwise grow for the life of the install.
    readonly property int maxStored: 200

    readonly property list<NotifData> notClosed: list.filter(n => !n.closed)
    readonly property list<NotifData> popups: list.filter(n => n.popup)

    property bool loaded
    property var appRules: ({})
    property list<var> knownApps: []

    readonly property var appAliases: ({
            discord: ["discord", "vesktop", "equibop", "webcord", "legcord", "armcord"],
            vesktop: ["vesktop", "discord", "equibop", "webcord"],
            equibop: ["equibop", "discord", "vesktop", "webcord"],
            whatsie: ["whatsie", "com.ktechpit.whatsie", "whatsapp", "whatsapp-for-linux", "zapzap", "wasistlos"],
            whatsapp: ["whatsapp", "whatsie", "com.ktechpit.whatsie", "whatsapp-for-linux", "zapzap", "wasistlos"],
            agy: ["agy", "antigravity", "antigravity-ide"],
            antigravity: ["antigravity", "antigravity-ide", "agy"],
            "antigravity cli": ["agy", "antigravity", "antigravity-ide"]
        })
    readonly property var terminalApps: ["foot", "kitty", "alacritty", "wezterm", "ghostty", "konsole", "gnome-terminal"]
    readonly property var ignoredGenericNames: ["shell", "notify-send", "caelestia", "caelestia-cli", "system"]

    // Write-through: everything routes through upstream's state module.
    function setDnd(value: bool): void {
        PersistentState.doNotDisturb = value;
    }

    function normalizeId(s: string): string {
        return (s ?? "").trim().toLowerCase().replace(/\.desktop$/, "");
    }

    function normalizeAddr(addr: string): string {
        const s = (addr ?? "").trim().toLowerCase();
        return s.startsWith("0x") ? s.slice(2) : s;
    }

    function isTerminalName(name: string): bool {
        return terminalApps.includes(normalizeId(name));
    }

    function addUniqueCandidate(list: var, value: string): void {
        const norm = normalizeId(value);
        if (norm && !ignoredGenericNames.includes(norm) && !list.includes(norm))
            list.push(norm);
    }

    function resolveDesktopEntry(notif: var): var {
        const de = (notif?.desktopEntry ?? "").trim();
        if (de) {
            const exact = DesktopEntries.byId(de) ?? DesktopEntries.heuristicLookup(de);
            if (exact)
                return exact;
        }
        const appName = (notif?.appName ?? "").trim();
        if (appName && !isTerminalName(appName)) {
            const byName = DesktopEntries.heuristicLookup(appName);
            if (byName)
                return byName;
        }
        const appIcon = (notif?.appIcon ?? "").trim();
        if (appIcon && !isTerminalName(appIcon)) {
            const byIcon = DesktopEntries.heuristicLookup(appIcon);
            if (byIcon)
                return byIcon;
        }
        return null;
    }

    function getNotifCandidates(notif: var): var {
        const candidates = [];
        addUniqueCandidate(candidates, notif?.desktopEntry ?? "");
        const entry = resolveDesktopEntry(notif);
        if (entry) {
            addUniqueCandidate(candidates, entry.id ?? "");
            addUniqueCandidate(candidates, entry.startupClass ?? "");
            addUniqueCandidate(candidates, entry.name ?? "");
        }
        addUniqueCandidate(candidates, notif?.appIcon ?? "");
        addUniqueCandidate(candidates, notif?.appName ?? "");

        const expanded = [...candidates];
        for (const c of candidates) {
            const aliases = appAliases[c];
            if (aliases) {
                for (const alias of aliases)
                    addUniqueCandidate(expanded, alias);
            }
        }
        return expanded;
    }

    function isWhatsAppNotif(notif: var): bool {
        return getNotifCandidates(notif).some(c => c.includes("whatsie") || c.includes("whatsapp"));
    }

    function findToplevelForNotif(notif: var): var {
        const toplevels = Hypr.toplevels.values.filter(t => t && (t.lastIpcObject?.mapped ?? true));
        if (toplevels.length === 0)
            return null;

        if (notif?.sourceAddress) {
            const targetAddr = normalizeAddr(notif.sourceAddress);
            const byAddr = toplevels.find(t => normalizeAddr(t.address) === targetAddr);
            if (byAddr)
                return byAddr;
        }

        if ((notif?.sourcePid ?? 0) > 0) {
            const byPid = toplevels.find(t => t.lastIpcObject?.pid === notif.sourcePid);
            if (byPid)
                return byPid;
        }

        const appLower = normalizeId(notif?.appName ?? "");
        const textBlob = `${notif?.summary ?? ""} ${notif?.body ?? ""}`.toLowerCase();
        const isTerminal = isTerminalName(appLower);

        if ((isTerminal || !appLower) && (textBlob.includes("antigravity") || textBlob.includes("agy"))) {
            const activeAddr = normalizeAddr(Hypr.activeToplevel?.address ?? "");
            const termToplevels = toplevels.filter(t => {
                const cls = normalizeId(t.lastIpcObject?.class ?? "");
                const initCls = normalizeId(t.lastIpcObject?.initialClass ?? "");
                return !appLower || cls === appLower || initCls === appLower;
            }).sort((a, b) => {
                const aFocused = normalizeAddr(a.address) === activeAddr ? 1 : 0;
                const bFocused = normalizeAddr(b.address) === activeAddr ? 1 : 0;
                return aFocused - bFocused;
            });

            const termPids = termToplevels.map(t => t.lastIpcObject?.pid ?? 0).filter(p => p > 0);
            const matchedPid = Hypr.extras.findWindowByDescendantProcess(termPids, ["agy", "antigravity"]);
            if (matchedPid > 0) {
                const byDesc = termToplevels.find(t => t.lastIpcObject?.pid === matchedPid);
                if (byDesc)
                    return byDesc;
            }
        }

        const candidates = getNotifCandidates(notif);
        if (candidates.length > 0) {
            const pickMatch = matches => {
                if (notif?.sourceWorkspace) {
                    const sameWs = matches.find(t => t.workspace?.name === notif.sourceWorkspace);
                    if (sameWs)
                        return sameWs;
                }
                const activeAddr = normalizeAddr(Hypr.activeToplevel?.address ?? "");
                return matches.find(t => t.workspace?.name?.startsWith("special:")) ?? matches.find(t => normalizeAddr(t.address) !== activeAddr) ?? matches[0];
            };

            const exactMatches = toplevels.filter(t => {
                const cls = normalizeId(t.lastIpcObject?.class ?? "");
                const initCls = normalizeId(t.lastIpcObject?.initialClass ?? "");
                return candidates.some(c => cls === c || initCls === c);
            });
            if (exactMatches.length > 0)
                return pickMatch(exactMatches);

            const fuzzyMatches = toplevels.filter(t => {
                const cls = normalizeId(t.lastIpcObject?.class ?? "");
                const initCls = normalizeId(t.lastIpcObject?.initialClass ?? "");
                return candidates.some(c => c.length >= 4 && (cls.includes(c) || initCls.includes(c)));
            });
            if (fuzzyMatches.length > 0)
                return pickMatch(fuzzyMatches);
        }

        if (appLower.length >= 3 && !isTerminal && !ignoredGenericNames.includes(appLower)) {
            const titleMatch = toplevels.find(t => (t.title ?? "").toLowerCase().includes(appLower));
            if (titleMatch)
                return titleMatch;
        }

        return null;
    }

    function focusToplevel(toplevel: var): void {
        if (!toplevel)
            return;

        const rawAddr = toplevel.address ?? "";
        const addr = rawAddr.startsWith("0x") ? rawAddr : `0x${rawAddr}`;
        const wsName = toplevel.workspace?.name ?? "";
        const wsId = toplevel.workspace?.id;
        const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";

        if (wsName.startsWith("special:")) {
            if (focusedSpecial !== wsName)
                Hypr.toggleSpecial(Hypr.trimWsName(wsName));
        } else {
            if (focusedSpecial.startsWith("special:"))
                Hypr.toggleSpecial(Hypr.trimWsName(focusedSpecial));

            const targetWs = wsId !== undefined && wsId > 0 ? wsId : wsName;
            if (targetWs !== "" && targetWs !== undefined)
                Hypr.focusWorkspace(targetWs);
        }

        if (rawAddr) {
            Hypr.dispatch(Hypr.usingLua ? `hl.dsp.focus({ window = "address:${addr}" })` : `focuswindow address:${addr}`);
        }
    }

    function findTrayItemForNotif(notif: var): var {
        const candidates = getNotifCandidates(notif);
        if (candidates.length === 0)
            return null;

        for (const item of SystemTray.items.values) {
            if (!item)
                continue;
            const id = normalizeId(item.id ?? "");
            const title = normalizeId(item.title ?? "");
            const tip = normalizeId(item.tooltipTitle ?? "");
            const icon = normalizeId(item.iconName ?? "");
            if (candidates.some(c => (id && (id === c || id.includes(c))) || (title && (title === c || title.includes(c))) || (tip && tip === c) || (icon && icon === c))) {
                return item;
            }
        }
        return null;
    }

    function snapshotNotif(notif: var): var {
        return {
            appName: notif?.appName ?? "",
            appIcon: notif?.appIcon ?? "",
            desktopEntry: notif?.desktopEntry ?? "",
            summary: notif?.summary ?? "",
            body: notif?.body ?? "",
            sourceAddress: notif?.sourceAddress ?? "",
            sourcePid: notif?.sourcePid ?? 0,
            sourceWorkspace: notif?.sourceWorkspace ?? ""
        };
    }

    function restoreMinimizedOrLaunch(snapshot: var, scheduleFollowup: bool): void {
        if (isWhatsAppNotif(snapshot) && CUtils.findExecutable("whatsie")) {
            Quickshell.execDetached(["whatsie", "--show-window"]);
            if (scheduleFollowup) {
                restoreCheckTimer.pendingNotif = snapshot;
                restoreCheckTimer.triedFallback = true;
                restoreCheckTimer.interval = 250;
                restoreCheckTimer.restart();
            }
            return;
        }

        const trayItem = findTrayItemForNotif(snapshot);
        if (trayItem) {
            trayItem.activate();
            if (scheduleFollowup) {
                restoreCheckTimer.pendingNotif = snapshot;
                restoreCheckTimer.triedFallback = true;
                restoreCheckTimer.interval = 250;
                restoreCheckTimer.restart();
            }
            return;
        }

        if (snapshot?.sourceWorkspace?.startsWith("special:")) {
            const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";
            if (focusedSpecial !== snapshot.sourceWorkspace)
                Hypr.toggleSpecial(Hypr.trimWsName(snapshot.sourceWorkspace));
            return;
        }

        if (!isTerminalName(snapshot?.appName ?? "")) {
            const entry = resolveDesktopEntry(snapshot);
            if (entry && !entry.runInTerminal) {
                entry.execute();
                if (scheduleFollowup) {
                    restoreCheckTimer.pendingNotif = snapshot;
                    restoreCheckTimer.triedFallback = true;
                    restoreCheckTimer.interval = 400;
                    restoreCheckTimer.restart();
                }
                return;
            }
        }

        if (snapshot?.sourceWorkspace) {
            const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";
            if (focusedSpecial.startsWith("special:"))
                Hypr.toggleSpecial(Hypr.trimWsName(focusedSpecial));
            Hypr.focusWorkspace(snapshot.sourceWorkspace);
        }
    }

    function activate(notif: NotifData, dismissPopup = true, invokeAction = true): void {
        if (!notif || notif.closed)
            return;

        if (dismissPopup)
            notif.popup = false;

        const snapshot = snapshotNotif(notif);
        const action = invokeAction ? notif.openAction : null;
        const canInvoke = Boolean(action && typeof action.invoke === "function");
        const toplevel = findToplevelForNotif(snapshot);

        if (toplevel) {
            if (canInvoke)
                action.invoke();
            focusToplevel(toplevel);
            return;
        }

        if (canInvoke) {
            action.invoke();
            restoreCheckTimer.pendingNotif = snapshot;
            restoreCheckTimer.triedFallback = false;
            restoreCheckTimer.interval = 220;
            restoreCheckTimer.restart();
            return;
        }

        restoreMinimizedOrLaunch(snapshot, true);
    }

    function isAppEnabled(appName: string): bool {
        if (!appName)
            return true;
        const rule = root.appRules[appName];
        return rule ? rule.enabled !== false : true;
    }

    function isAppPopups(appName: string): bool {
        if (!appName)
            return true;
        const rule = root.appRules[appName];
        return rule ? rule.popups !== false : true;
    }

    function appIconFor(appName: string): string {
        const known = root.knownApps.find(app => app.appName === appName);
        return known?.appIcon ?? root.appRules[appName]?.appIcon ?? "";
    }

    function setAppEnabled(appName: string, enabled: bool): void {
        if (!appName)
            return;
        const updated = Object.assign({}, root.appRules);
        const existing = updated[appName] || {};
        updated[appName] = Object.assign({}, existing, {
            enabled: enabled,
            appIcon: existing.appIcon || root.appIconFor(appName)
        });
        root.appRules = updated;
        appRulesFile.setText(JSON.stringify(updated, null, 2));
        root.updateKnownApps();
    }

    function setAppPopups(appName: string, popups: bool): void {
        if (!appName)
            return;
        const updated = Object.assign({}, root.appRules);
        const existing = updated[appName] || {};
        updated[appName] = Object.assign({}, existing, {
            popups: popups,
            appIcon: existing.appIcon || root.appIconFor(appName)
        });
        root.appRules = updated;
        appRulesFile.setText(JSON.stringify(updated, null, 2));
        root.updateKnownApps();
    }

    function updateKnownApps(): void {
        const appMap = {};

        for (const notif of root.list) {
            const name = (notif.appName || notif.notification?.appName || "").trim();
            if (!name)
                continue;
            if (!appMap[name]) {
                appMap[name] = {
                    appName: name,
                    appIcon: (notif.appIcon || notif.notification?.appIcon || "").trim(),
                    count: 1
                };
            } else {
                appMap[name].count++;
                if (!appMap[name].appIcon)
                    appMap[name].appIcon = (notif.appIcon || notif.notification?.appIcon || "").trim();
            }
        }

        for (const name of Object.keys(root.appRules)) {
            if (!appMap[name]) {
                appMap[name] = {
                    appName: name,
                    appIcon: root.appRules[name]?.appIcon || "",
                    count: 0
                };
            }
        }

        root.knownApps = Object.values(appMap).map(app => {
            const rule = root.appRules[app.appName] || {};
            return {
                appName: app.appName,
                appIcon: app.appIcon || rule.appIcon || "",
                count: app.count,
                enabled: rule.enabled !== false,
                popups: rule.popups !== false
            };
        }).sort((a, b) => a.appName.localeCompare(b.appName));
    }

    function hasFullscreen(): bool {
        for (const monitor of Hypr.monitors.values) {
            if (monitor?.activeWorkspace?.toplevels.values.some(t => t.lastIpcObject.fullscreen > 1))
                return true;
        }
        return false;
    }

    function shouldShowPopup(): bool {
        if (PersistentState.doNotDisturb || ShellState.anySidebarOpen())
            return false;
        if (GlobalConfig.notifs.fullscreen === NotifsFullscreen.Off && hasFullscreen())
            return false;
        return true;
    }

    function trimList(): void {
        if (root.list.length <= root.maxStored)
            return;
        const drop = root.list.slice(root.maxStored);
        root.list = root.list.slice(0, root.maxStored);
        for (const notif of drop) {
            if (notif.notification)
                notif.notification.dismiss();
            notif.closed = true;
            notif.destroy();
        }
    }

    function clear(): void {
        const toClose = [];
        for (let i = 0; i < root.list.length; i++)
            toClose.push(root.list[i]);
        for (let i = 0; i < toClose.length; i++)
            toClose[i].close();
    }

    function addCustomNotification(summary: string, body: string, appIcon: string, actions: list<var>, expanded: bool): NotifData {
        const notif = notifComp.createObject(root, { // qmllint disable incompatible-type
            popup: root.shouldShowPopup(),
            resident: true,
            summary: summary,
            body: body,
            appIcon: appIcon,
            appName: "Quick Share",
            actions: actions,
            forceExpand: expanded ? true : false
        });
        root.list = [notif, ...root.list];
        if (notif.ageMins < 1)
            ageTimer.interval = 15000;
        return notif;
    }

    onListChanged: {
        if (loaded)
            saveTimer.restart();
        updateKnownApps();
    }

    Connections {
        function onDoNotDisturbChanged(): void {
            if (!GlobalConfig.utilities.toasts.dndChanged)
                return;

            if (PersistentState.doNotDisturb)
                Toaster.toast(Tr.tr("Do not disturb enabled"), Tr.tr("Popup notifications are now disabled"), "do_not_disturb_on");
            else
                Toaster.toast(Tr.tr("Do not disturb disabled"), Tr.tr("Popup notifications are now enabled"), "do_not_disturb_off");
        }

        target: PersistentState
    }

    Timer {
        id: ageTimer

        running: root.notClosed.length > 0
        repeat: true
        interval: 15000
        onTriggered: {
            const now = Date.now();
            let hasSubMinute = false;
            const active = root.notClosed;
            for (let i = 0; i < active.length; i++) {
                active[i].updateTimeStr(now);
                if (active[i].ageMins < 1)
                    hasSubMinute = true;
            }
            interval = hasSubMinute ? 15000 : 60000;
        }
    }

    Timer {
        id: saveTimer

        interval: 1000
        onTriggered: storage.setText(JSON.stringify(root.notClosed.slice(0, root.maxStored).map(n => ({
                    time: n.time,
                    id: n.id,
                    summary: n.summary,
                    body: n.body,
                    appIcon: n.appIcon,
                    appName: n.appName,
                    desktopEntry: n.desktopEntry,
                    sourceAddress: n.sourceAddress,
                    sourcePid: n.sourcePid,
                    sourceWorkspace: n.sourceWorkspace,
                    image: n.image,
                    expireTimeout: n.expireTimeout,
                    urgency: n.urgency,
                    resident: n.resident,
                    hasActionIcons: n.hasActionIcons,
                    actions: n.actions
                }))))
    }

    Timer {
        id: restoreCheckTimer

        property var pendingNotif: null
        property bool triedFallback: false

        onTriggered: {
            const snap = pendingNotif;
            if (!snap)
                return;

            const toplevel = root.findToplevelForNotif(snap);
            if (toplevel) {
                pendingNotif = null;
                root.focusToplevel(toplevel);
                return;
            }

            if (!triedFallback) {
                root.restoreMinimizedOrLaunch(snap, true);
            } else {
                pendingNotif = null;
                if (snap.sourceWorkspace?.startsWith("special:")) {
                    const focusedSpecial = Hypr.focusedMonitor?.lastIpcObject?.specialWorkspace?.name ?? "";
                    if (focusedSpecial !== snap.sourceWorkspace)
                        Hypr.toggleSpecial(Hypr.trimWsName(snap.sourceWorkspace));
                }
            }
        }
    }

    NotificationServer {
        id: server

        keepOnReload: false
        actionsSupported: true
        bodyHyperlinksSupported: true
        bodyImagesSupported: true
        bodyMarkupSupported: true
        imageSupported: true
        persistenceSupported: true

        onNotification: notif => {
            notif.tracked = true;

            const name = (notif.appName || "").trim();
            if (name && !root.isAppEnabled(name)) {
                notif.close();
                return;
            }

            const toplevels = Hypr.toplevels.values;
            const windowPids = [];
            for (const t of toplevels) {
                const pid = t?.lastIpcObject?.pid;
                if (pid > 0)
                    windowPids.push(pid);
            }
            const hintPid = Number(notif.hints?.["sender-pid"] ?? notif.hints?.["pid"] ?? 0) || 0;
            const excluded = root.list.map(n => n.notifierPid).filter(p => p > 0);
            const resolved = Hypr.extras.resolveNotificationSource(windowPids, name, notif.summary ?? "", hintPid, excluded);

            let sourceToplevel = null;
            let notifierPid = 0;
            const summaryStr = notif.summary ?? "";
            const bodyStr = notif.body ?? "";
            const textLower = `${summaryStr} ${bodyStr}`.toLowerCase();
            if ((resolved?.windowPid ?? 0) > 0) {
                sourceToplevel = toplevels.find(t => t?.lastIpcObject?.pid === resolved.windowPid) ?? null;
                notifierPid = resolved.notifierPid ?? 0;
            } else if (!root.isTerminalName(name) || textLower.includes("antigravity") || textLower.includes("agy")) {
                sourceToplevel = root.findToplevelForNotif({
                    appName: name,
                    appIcon: notif.appIcon ?? "",
                    desktopEntry: notif.desktopEntry ?? "",
                    summary: summaryStr,
                    body: bodyStr
                });
            }

            const canPopup = root.shouldShowPopup() && (!name || root.isAppPopups(name));
            const comp = notifComp.createObject(root, {
                popup: canPopup,
                notification: notif,
                sourceAddress: sourceToplevel?.address ?? "",
                sourcePid: sourceToplevel?.lastIpcObject?.pid ?? 0,
                notifierPid: notifierPid,
                sourceWorkspace: sourceToplevel?.workspace?.name ?? ""
            });
            root.list = [comp, ...root.list];
            if (comp.ageMins < 1)
                ageTimer.interval = 15000;
            root.trimList();

            if (!PersistentState.doNotDisturb && canPopup && notif.appName !== "aether" && !GlobalConfig.audio.sounds.disabledNotifApps.includes(notif.appName))
                Audio.playNotification();
        }
    }

    FileView {
        id: storage

        printErrors: false
        path: `${Paths.state}/notifs.json`
        // Notification bodies can be private; the default 0644 exposes them to local users.
        onSaved: Quickshell.execDetached(["chmod", "600", path])
        onLoaded: {
            let data = [];
            try {
                const content = text().trim();
                if (content.length > 0)
                    data = JSON.parse(content);
            } catch (e) {
                console.warn("Failed to parse notifications JSON:", e);
                data = [];
            }
            if (Array.isArray(data)) {
                for (const notif of data.slice(0, root.maxStored)) {
                    if (!notif)
                        continue;
                    const properties = Object.assign({}, notif);

                    // Backwards compatibility for old notifications
                    if (properties.notificationId === undefined && properties.id !== undefined)
                        properties.notificationId = properties.id;

                    delete properties.id;
                    root.list.push(notifComp.createObject(root, properties));
                }
                root.list.sort((a, b) => (b?.time ?? 0) - (a?.time ?? 0));
            }
            root.loaded = true;
            root.updateKnownApps();
            pruneImages.running = true;
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.loaded = true;
                root.updateKnownApps();
                Qt.callLater(() => setText("[]"));
            }
        }
    }

    FileView {
        id: appRulesFile

        printErrors: false
        path: `${Paths.state}/notif-apps.json`

        onLoaded: {
            try {
                const content = text().trim();
                const parsed = content.length > 0 ? JSON.parse(content) : {};
                root.appRules = parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({});
            } catch (e) {
                console.warn("Failed to parse notification app rules JSON:", e);
                root.appRules = ({});
            }
            root.updateKnownApps();
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.appRules = ({});
                root.updateKnownApps();
            }
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "clearNotifs"
        description: "Clear all notifications"
        onPressed: root.clear()
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "toggleDnd"
        description: "Toggle do not disturb"
        onPressed: {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }
    }

    IpcHandler {
        function clear(): void {
            root.clear();
        }

        function isDndEnabled(): bool {
            return PersistentState.doNotDisturb;
        }

        function toggleDnd(): void {
            PersistentState.doNotDisturb = !PersistentState.doNotDisturb;
        }

        function enableDnd(): void {
            PersistentState.doNotDisturb = true;
        }

        function disableDnd(): void {
            PersistentState.doNotDisturb = false;
        }

        target: "notifs"
    }

    Component {
        id: notifComp

        NotifData {}
    }

    // Delete cache images the persisted history no longer names. Only files older than an hour
    // are considered, so an image cached for a notification that is still being saved survives.
    Process {
        id: pruneImages

        running: false
        command: ["sh", "-c", 'find "$1" -type f ! -newermt "-1 hour" 2>/dev/null | while IFS= read -r f; do grep -qF -- "$f" "$2" || rm -f -- "$f"; done', "sh", Paths.notifimagecache, `${Paths.state}/notifs.json`]
    }
}
