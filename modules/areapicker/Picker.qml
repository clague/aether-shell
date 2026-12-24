pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Aether
import Aether.I18n
import qs.components
import qs.components.effects
import qs.services

MouseArea {
    id: root

    required property LazyLoader loader
    required property ShellScreen screen

    property bool onClient
    property var targetClient: null
    property bool dragging: false

    property real realBorderWidth: onClient ? (Hypr.options["general:border_size"] ?? 1) : 2
    property real realRounding: onClient ? (Hypr.options["decoration:rounding"] ?? 0) : 0

    property real ssx
    property real ssy

    property real sx: 0
    property real sy: 0
    property real ex: screen.width
    property real ey: screen.height

    property real rsx: Math.min(sx, ex)
    property real rsy: Math.min(sy, ey)
    property real sw: Math.abs(sx - ex)
    property real sh: Math.abs(sy - ey)

    // Mouse coordinates rarely land exactly on the output edge (the last pixel is at
    // width - 1), and a fractional end loses a pixel in save()'s ceil/floor crop. Snap
    // both drag ends to the screen bounds when they get close, so selecting the whole
    // output yields the full 2560x1440 buffer instead of 2558x1438.
    readonly property real edgeSnap: 4

    property list<var> clients: {
        const mon = Hypr.monitorFor(screen);
        if (!mon)
            return [];

        // A monitor object can exist with an empty lastIpcObject -- during startup before
        // the first IPC reply, and for the whole run under a compositor that is not
        // Hyprland. The `!mon` check above does not cover that.
        const special = mon.lastIpcObject?.specialWorkspace;
        // Special workspaces have no numeric id in hyprctl's client JSON, only a name; filter
        // by the visible workspace name so a picker opened on special:music still finds its
        // windows.
        const wsName = special?.name ? special.name : mon.activeWorkspace?.name;
        if (!wsName)
            return [];

        const all = Hypr.toplevels?.values ?? [];
        return all.filter(client => client.lastIpcObject?.workspace?.name === wsName && !Hypr.isToplevelIgnored(client)).sort((a, b) => {
            // Pinned first, then fullscreen, then floating, then any other
            const ac = a?.lastIpcObject;
            const bc = b?.lastIpcObject;
            if (!ac || !bc)
                return !ac - !bc; // Missing IPC last
            return (bc.pinned - ac.pinned) || ((bc.fullscreen !== 0) - (ac.fullscreen !== 0)) || (bc.floating - ac.floating);
        });
    }

    // Screenshots are handed to other processes, but they belong to this session: a fixed name in
    // /tmp is shared with every local user and survives the logout it was made in.
    readonly property string tmpDir: `${Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"}/aether`

    function snapX(x: real): real {
        if (x <= root.edgeSnap)
            return 0;
        if (x >= root.screen.width - root.edgeSnap)
            return root.screen.width;
        return x;
    }

    function snapY(y: real): real {
        if (y <= root.edgeSnap)
            return 0;
        if (y >= root.screen.height - root.edgeSnap)
            return root.screen.height;
        return y;
    }

    function checkClientRects(x: real, y: real): void {
        targetClient = null;
        onClient = false;

        for (const client of clients) {
            if (!client)
                continue;

            const ipc = client.lastIpcObject;
            if (!ipc?.at || !ipc?.size)
                continue;

            let {
                at: [cx, cy],
                size: [cw, ch]
            } = ipc;
            cx -= screen.x;
            cy -= screen.y;
            if (cx <= x && cy <= y && cx + cw >= x && cy + ch >= y) {
                targetClient = client;
                onClient = true;
                sx = cx;
                sy = cy;
                ex = cx + cw;
                ey = cy + ch;
                break;
            }
        }
    }

    function captureWindow(id: string): void {
        const args = [Quickshell.shellPath("bin/aether"), "screenshot", "-w", String(id)];
        if (root.loader.clipboardOnly) {
            args.push("--clipboard");
            Toaster.toast(Tr.tr("Screenshot taken"), Tr.tr("Screenshot copied to clipboard"), "screenshot_monitor");
        }
        Quickshell.execDetached(args);
    }

    function save(): void {
        const isSearch = root.loader.searchMode;
        CUtils.mkdirp(root.tmpDir);
        const tmpfile = isSearch ? Qt.resolvedUrl(`${root.tmpDir}/search.png`) : Qt.resolvedUrl(`${root.tmpDir}/picker-${Quickshell.processId}-${Date.now()}.png`);
        CUtils.saveItem(screencopy, tmpfile, Qt.rect(Math.ceil(rsx), Math.ceil(rsy), Math.floor(sw), Math.floor(sh)), path => {
            if (isSearch) {
                // Search mode only captures; whatever consumes the file does so itself.
            } else if (root.loader.clipboardOnly) {
                // The caelestia CLI has no --file/--copy flags in the version this shell
                // supports; copy the captured region directly instead.
                Quickshell.execDetached(["sh", "-c", 'wl-copy --type image/png < "$1"', "sh", path]);
                Toaster.toast(Tr.tr("Screenshot taken"), Tr.tr("Screenshot copied to clipboard"), "screenshot_monitor");
            } else {
                Quickshell.execDetached([Quickshell.shellPath("bin/aether"), "ipc", "screenshoteditor", "openOn", path, root.screen.name]);
            }
            Audio.playCameraClick();
            closeAnim.start();
        });
    }

    onClientsChanged: checkClientRects(mouseX, mouseY)

    anchors.fill: parent
    opacity: 0
    hoverEnabled: true
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    cursorShape: Qt.CrossCursor

    Component.onCompleted: {
        Hypr.extras.refreshOptions();

        // Break binding if frozen
        if (loader.freeze)
            clients = clients;

        opacity = 1;

        const ipc = clients[0]?.lastIpcObject;
        if (ipc?.at && ipc?.size) {
            const cx = ipc.at[0] - screen.x;
            const cy = ipc.at[1] - screen.y;
            targetClient = clients[0];
            onClient = true;
            sx = cx;
            sy = cy;
            ex = cx + ipc.size[0];
            ey = cy + ipc.size[1];
        } else {
            sx = 0;
            sy = 0;
            ex = screen.width;
            ey = screen.height;
        }
    }

    onPressed: event => {
        if (event.button === Qt.RightButton) {
            closeAnim.start();
            return;
        }
        root.dragging = false;
        ssx = snapX(event.x);
        ssy = snapY(event.y);
        // A click on a window selects that window; moving more than a few pixels turns it into
        // an ordinary region selection.
        checkClientRects(event.x, event.y);
    }

    onReleased: event => {
        if (closeAnim.running)
            return;

        if (root.dragging) {
            ex = snapX(event.x);
            ey = snapY(event.y);
        } else {
            const id = root.targetClient?.lastIpcObject?.stableId;
            if (id) {
                root.captureWindow(String(id));
                closeAnim.start();
                return;
            }
        }

        if (root.loader.freeze) {
            save();
        } else {
            overlay.visible = border.visible = false;
            screencopy.visible = false;
            screencopy.active = true;
        }
    }

    onPositionChanged: event => {
        if (closeAnim.running)
            return;
        const x = event.x;
        const y = event.y;

        if (!pressed) {
            checkClientRects(x, y);
            return;
        }

        if (!root.dragging && Math.hypot(x - ssx, y - ssy) > 4) {
            root.dragging = true;
            onClient = false;
            targetClient = null;
        }

        if (root.dragging) {
            sx = ssx;
            sy = ssy;
            ex = snapX(x);
            ey = snapY(y);
        } else {
            checkClientRects(x, y);
        }
    }

    focus: true
    Keys.onEscapePressed: closeAnim.start()

    SequentialAnimation {
        id: closeAnim

        PropertyAction {
            target: root.loader
            property: "closing"
            value: true
        }
        ParallelAnimation {
            Anim {
                target: root
                property: "opacity"
                to: 0
                type: Anim.StandardLarge
            }
            Anim {
                target: root
                properties: "rsx,rsy"
                to: 0
            }
            Anim {
                target: root
                property: "sw"
                to: root.screen.width
            }
            Anim {
                target: root
                property: "sh"
                to: root.screen.height
            }
        }
        PropertyAction {
            target: root.loader
            property: "activeAsync"
            value: false
        }
    }

    Process {
        running: true
        command: ["hyprctl", "cursorpos", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const pos = JSON.parse(text);
                root.checkClientRects(pos.x - root.screen.x, pos.y - root.screen.y);
            }
        }
    }

    Loader {
        id: screencopy

        asynchronous: true
        anchors.fill: parent

        active: root.loader.freeze

        sourceComponent: ScreencopyView {
            captureSource: root.screen

            onHasContentChanged: {
                if (hasContent && !root.loader.freeze) {
                    overlay.visible = border.visible = true;
                    root.save();
                }
            }
        }
    }

    StyledRect {
        id: overlay

        anchors.fill: parent
        color: Colours.palette.m3secondaryContainer
        opacity: 0.3

        layer.enabled: true
        layer.effect: Mask {
            maskSource: selectionWrapper
            maskInverted: true
        }
    }

    Item {
        id: selectionWrapper

        anchors.fill: parent
        layer.enabled: true
        visible: false

        Rectangle {
            id: selectionRect

            radius: root.realRounding
            x: root.rsx
            y: root.rsy
            implicitWidth: root.sw
            implicitHeight: root.sh
        }
    }

    Rectangle {
        id: border

        color: "transparent"
        radius: root.realRounding > 0 ? root.realRounding + root.realBorderWidth : 0
        border.width: root.realBorderWidth
        border.color: Colours.palette.m3primary

        x: selectionRect.x - root.realBorderWidth
        y: selectionRect.y - root.realBorderWidth
        implicitWidth: selectionRect.implicitWidth + root.realBorderWidth * 2
        implicitHeight: selectionRect.implicitHeight + root.realBorderWidth * 2

        Behavior on border.color {
            CAnim {}
        }
    }

    Behavior on opacity {
        Anim {
            type: Anim.StandardLarge
        }
    }

    Behavior on rsx {
        enabled: !root.pressed

        Anim {}
    }

    Behavior on rsy {
        enabled: !root.pressed

        Anim {}
    }

    Behavior on sw {
        enabled: !root.pressed

        Anim {}
    }

    Behavior on sh {
        enabled: !root.pressed

        Anim {}
    }
}
