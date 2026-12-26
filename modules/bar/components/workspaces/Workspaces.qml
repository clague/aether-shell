pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Aether.Config
import qs.components
import qs.services

StyledClippingRect {
    id: root

    required property ShellScreen screen
    required property bool fullscreen

    readonly property HyprlandMonitor barMonitor: GlobalConfig.bar.workspaces.perMonitorWorkspaces ? Hypr.monitorFor(screen) : Hypr.focusedMonitor
    readonly property bool onSpecial: !!Hypr.specialWorkspaceFor(barMonitor)
    readonly property string activeWsAddress: barMonitor?.activeWorkspace?.address ?? "1"
    readonly property int activeWsId: Math.max(1, Number(activeWsAddress) || 1)

    readonly property var occupied: {
        const occ = {};
        for (const ws of Hypr.workspaces.values) {
            if (Hypr.isSpecialWorkspace(ws))
                continue;
            const id = Number(ws.address) || ws.id;
            if (Number.isInteger(id))
                occ[id] = ws.lastIpcObject.windows > 0;
        }
        return occ;
    }
    readonly property int groupOffset: Math.floor((activeWsId - 1) / Config.bar.workspaces.shown) * Config.bar.workspaces.shown

    property real blur: onSpecial ? 1 : 0

    readonly property bool isHorizontal: Config.bar.position === "top" || Config.bar.position === "bottom"

    implicitWidth: isHorizontal ? (layout.implicitWidth + Tokens.padding.small) : Tokens.sizes.bar.innerWidth
    implicitHeight: isHorizontal ? Tokens.sizes.bar.innerWidth : (layout.implicitHeight + Tokens.padding.small)

    color: Colours.tPalette.m3surfaceContainer
    radius: Tokens.rounding.full

    Item {
        anchors.fill: parent
        scale: root.onSpecial ? 0.8 : 1
        opacity: root.onSpecial ? 0.5 : 1
        visible: !root.fullscreen

        layer.enabled: root.blur > 0
        layer.effect: MultiEffect {
            blurEnabled: true
            blur: root.blur
            blurMax: 32
        }

        Item {
            id: occupiedBgHost

            property bool active: Config.bar.workspaces.occupiedBg
            property var item: null
            property var component: null

            function load(): void {
                if (item || !active)
                    return;
                if (!component)
                    component = Qt.createComponent("OccupiedBg.qml");
                if (component.status !== Component.Ready) {
                    console.warn("Failed to load occupied background:", component.errorString());
                    return;
                }
                item = component.createObject(occupiedBgHost, {
                    workspaces: workspaces,
                    occupied: root.occupied,
                    groupOffset: root.groupOffset
                });
                if (!item)
                    return;
                item.anchors.fill = occupiedBgHost;
                item.workspaces = Qt.binding(() => workspaces);
                item.occupied = Qt.binding(() => root.occupied);
                item.groupOffset = Qt.binding(() => root.groupOffset);
            }

            function unload(): void {
                if (!item)
                    return;
                item.destroy();
                item = null;
            }

            anchors.fill: parent
            anchors.margins: Tokens.padding.extraSmall

            onActiveChanged: {
                if (active)
                    load();
                else
                    unload();
            }

            Component.onCompleted: {
                if (active)
                    load();
            }
        }

        GridLayout {
            id: layout

            anchors.centerIn: parent
            columns: root.isHorizontal ? -1 : 1
            rows: root.isHorizontal ? 1 : -1
            flow: root.isHorizontal ? GridLayout.LeftToRight : GridLayout.TopToBottom
            columnSpacing: Math.floor(Tokens.spacing.small)
            rowSpacing: Math.floor(Tokens.spacing.small)

            Repeater {
                id: workspaces

                model: Config.bar.workspaces.shown

                Workspace {
                    activeWsId: root.activeWsId
                    occupied: root.occupied
                    groupOffset: root.groupOffset
                }
            }
        }

        Loader {
            asynchronous: true
            anchors.horizontalCenter: root.isHorizontal ? undefined : parent.horizontalCenter
            anchors.verticalCenter: root.isHorizontal ? parent.verticalCenter : undefined
            active: Config.bar.workspaces.activeIndicator

            sourceComponent: ActiveIndicator {
                activeWsId: root.activeWsId
                workspaces: workspaces
                mask: layout
                fullscreen: root.fullscreen
            }
        }

        MouseArea {
            anchors.fill: layout
            onClicked: event => {
                const ws = (layout.childAt(event.x, event.y) as Workspace)?.ws;
                if (!ws)
                    return;
                if (String(root.activeWsId) !== String(ws))
                    Hypr.focusWorkspace(String(ws));
                else
                    Hypr.toggleSpecial("special");
            }
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Item {
        id: specialWs

        property bool active: opacity > 0
        property var item: null
        property var component: null

        function load(): void {
            if (item || !active)
                return;
            if (!component)
                component = Qt.createComponent("SpecialWorkspaces.qml");
            if (component.status !== Component.Ready) {
                console.warn("Failed to load special workspaces:", component.errorString());
                return;
            }
            item = component.createObject(specialWs, {
                screen: root.screen
            });
            if (item)
                item.anchors.fill = specialWs;
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
        }

        anchors.fill: parent
        anchors.margins: Tokens.padding.extraSmall

        scale: root.onSpecial ? 1 : 0.5
        opacity: root.onSpecial ? 1 : 0

        onActiveChanged: {
            if (active)
                load();
            else
                unload();
        }

        Component.onCompleted: {
            if (active)
                load();
        }

        Behavior on scale {
            Anim {}
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Behavior on blur {
        Anim {
            type: Anim.StandardSmall
        }
    }
}
