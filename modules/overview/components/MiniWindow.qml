pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import Quickshell.Widgets
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.utils
import qs.modules.overview

Item {
    id: root

    required property HyprlandToplevel modelData
    required property HyprlandMonitor monitor
    required property real cardWidth
    required property real cardHeight
    property bool isHighlighted: false

    readonly property bool isClosing: !!modelData?.address && !!OverviewState.closingAddresses[String(modelData.address)]
    readonly property var ipc: modelData?.lastIpcObject ?? ({})
    readonly property list<int> at: ipc.at ?? [0, 0]
    readonly property list<int> size: ipc.size ?? [100, 100]

    readonly property real monX: monitor?.x ?? 0
    readonly property real monY: monitor?.y ?? 0
    readonly property real monW: (monitor?.width && monitor.width > 0) ? monitor.width : 1920
    readonly property real monH: (monitor?.height && monitor.height > 0) ? monitor.height : 1080

    readonly property real targetX: Math.round(Math.max(0, Math.min(cardWidth - 20, (at[0] - monX) / monW * cardWidth)))
    readonly property real targetY: Math.round(Math.max(0, Math.min(cardHeight - 20, (at[1] - monY) / monH * cardHeight)))
    readonly property real targetW: Math.round(Math.max(36, Math.min(cardWidth - targetX, size[0] / monW * cardWidth)))
    readonly property real targetH: Math.round(Math.max(28, Math.min(cardHeight - targetY, size[1] / monH * cardHeight)))

    signal closeRequested

    x: targetX
    y: targetY
    width: targetW
    height: targetH
    z: dragArea.drag.active ? 2 : (ipc.floating === true ? 1 : 0)

    // Drag support
    Drag.active: dragArea.drag.active

    Drag.keys: ["window"]
    Drag.source: root.modelData
    Drag.hotSpot.x: Math.round(width * OverviewState.windowDragOffsetX)
    Drag.hotSpot.y: Math.round(height * OverviewState.windowDragOffsetY)

    Behavior on x {
        enabled: !dragArea.drag.active

        Anim {}
    }
    Behavior on y {
        enabled: !dragArea.drag.active

        Anim {}
    }
    Behavior on width {
        Anim {}
    }
    Behavior on height {
        Anim {}
    }

    StyledRect {
        id: bg

        anchors.fill: parent
        radius: Tokens.rounding.small

        color: Colours.layer(Colours.palette.m3surfaceContainerHighest, 1)
        border.width: root.isHighlighted || hoverHandler.hovered ? 1.5 : 1
        border.color: root.isHighlighted ? Colours.palette.m3primary : (hoverHandler.hovered ? Colours.palette.m3outline : Colours.palette.m3outlineVariant)

        opacity: root.isClosing ? 0.25 : (dragArea.drag.active ? 0.6 : 1.0)

        Behavior on border.color {
            CAnim {}
        }
        Behavior on opacity {
            Anim {}
        }

        // Live Window Preview + Header clipped cleanly to rounded corners
        ClippingWrapperRectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: "transparent"
            radius: Tokens.rounding.small

            Item {
                anchors.fill: parent

                SafeScreencopy {
                    id: screencopy

                    anchors.fill: parent
                    captureSource: (root.visible && !root.isClosing) ? (root.modelData?.wayland ?? null) : null // qmllint disable unresolved-type
                    sourceRevision: {
                        const ipc = root.modelData?.lastIpcObject;
                        return ipc?.size ? `${ipc.size[0]}x${ipc.size[1]}@${ipc.monitor ?? ""}` : "";
                    }
                    sourceTitle: root.modelData?.title ?? ""
                    live: root.visible && !root.isClosing
                    stabilizeDelay: 80
                    highQualityScaling: true
                    constraintSize.width: Math.max(1, root.targetW)
                    constraintSize.height: Math.max(1, root.targetH)
                    visible: screencopy.captureSource !== null
                }

                // Top bar overlay on top of the live screencopy
                StyledRect {
                    id: topBar

                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    height: Math.round(Math.min(28, Math.max(22, root.height * 0.28)))
                    radius: Tokens.rounding.small
                    color: Colours.layer(Colours.palette.m3surfaceContainerHighest, 1)
                    opacity: hoverHandler.hovered || screencopy.captureSource === null ? 0.95 : 0.75

                    Behavior on opacity {
                        Anim {}
                    }

                    Row {
                        anchors.left: parent.left
                        anchors.right: closeBtn.visible ? closeBtn.left : parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Tokens.padding.extraSmall
                        anchors.rightMargin: Tokens.padding.extraSmall
                        spacing: Tokens.spacing.extraSmall
                        clip: true

                        IconImage {
                            id: icon

                            asynchronous: true
                            source: Icons.getAppIcon(root.ipc.class || root.ipc.initialClass || "", "image-missing")
                            implicitWidth: Math.min(14, topBar.height - 4)
                            implicitHeight: Math.min(14, topBar.height - 4)
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            id: titleText

                            text: root.modelData?.title || root.ipc.class || Tr.tr("Window")
                            font: Tokens.font.label.builders.medium.weight(Font.DemiBold).build()
                            color: Colours.palette.m3onSurface
                            elide: Text.ElideRight
                            width: parent.width - icon.width - Tokens.spacing.extraSmall
                            anchors.verticalCenter: parent.verticalCenter
                            visible: root.width > 55
                        }
                    }

                    // Close button on hover
                    IconButton {
                        id: closeBtn

                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.rightMargin: 2
                        implicitWidth: Math.min(16, topBar.height - 2)
                        implicitHeight: Math.min(16, topBar.height - 2)
                        icon: "close"
                        visible: hoverHandler.hovered && !root.isClosing && root.width > 48 && root.height > 24
                    }
                }
            }
        }

        MouseArea {
            id: dragArea

            property bool wasDragged: false
            property bool pressOnClose: false
            property real pressX: 0
            property real pressY: 0

            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.MiddleButton
            drag.target: root
            drag.axis: Drag.XAndYAxis

            onPressed: mouse => {
                wasDragged = false;
                OverviewState.dragHasPosition = false;
                pressX = mouse.x;
                pressY = mouse.y;
                const closePos = closeBtn.mapToItem(dragArea, 0, 0);
                pressOnClose = closeBtn.visible && mouse.x >= closePos.x && mouse.x <= closePos.x + closeBtn.width && mouse.y >= closePos.y && mouse.y <= closePos.y + closeBtn.height;
                OverviewState.windowDragOffsetX = root.width > 0 ? pressX / root.width : 0.5;
                OverviewState.windowDragOffsetY = root.height > 0 ? pressY / root.height : 0.5;
            }

            onPositionChanged: mouse => {
                if (Math.abs(mouse.x - pressX) > 5 || Math.abs(mouse.y - pressY) > 5)
                    wasDragged = true;
            }

            onReleased: mouse => {
                if (wasDragged) {
                    const scene = dragArea.mapToItem(null, mouse.x, mouse.y);
                    OverviewState.dragGlobalX = root.monX + scene.x;
                    OverviewState.dragGlobalY = root.monY + scene.y;
                    OverviewState.dragHasPosition = true;
                    root.Drag.drop();
                    root.x = Qt.binding(() => root.targetX);
                    root.y = Qt.binding(() => root.targetY);
                }
            }

            onClicked: mouse => {
                if (wasDragged || root.isClosing || !root.modelData)
                    return;
                if (pressOnClose) {
                    OverviewState.closeWindow(root.modelData);
                } else if (mouse.button === Qt.MiddleButton) {
                    OverviewState.closeWindow(root.modelData);
                } else if (mouse.button === Qt.LeftButton) {
                    OverviewState.focusWindow(root.modelData, () => root.closeRequested());
                }
            }
        }

        HoverHandler {
            id: hoverHandler
        }
    }
}
