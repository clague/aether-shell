pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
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

    // Write-through: everything routes through upstream's state module.
    function setDnd(value: bool): void {
        PersistentState.doNotDisturb = value;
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
        return notif;
    }

    onListChanged: {
        if (loaded)
            saveTimer.restart();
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
        id: saveTimer

        interval: 1000
        onTriggered: storage.setText(JSON.stringify(root.notClosed.slice(0, root.maxStored).map(n => ({
                    time: n.time,
                    id: n.id,
                    summary: n.summary,
                    body: n.body,
                    appIcon: n.appIcon,
                    appName: n.appName,
                    image: n.image,
                    expireTimeout: n.expireTimeout,
                    urgency: n.urgency,
                    resident: n.resident,
                    hasActionIcons: n.hasActionIcons,
                    actions: n.actions
                }))))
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

            const comp = notifComp.createObject(root, {
                popup: root.shouldShowPopup(),
                notification: notif
            });
            root.list = [comp, ...root.list];
            root.trimList();

            if (!PersistentState.doNotDisturb && notif.appName !== "aether" && !GlobalConfig.audio.sounds.disabledNotifApps.includes(notif.appName))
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
            pruneImages.running = true;
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.loaded = true;
                Qt.callLater(() => setText("[]"));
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
