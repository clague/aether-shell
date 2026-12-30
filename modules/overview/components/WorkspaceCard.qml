pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import Quickshell.Widgets
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.images
import qs.services
import qs.modules.overview

Item {
    id: root

    required property HyprlandWorkspace modelData
    required property HyprlandMonitor monitor
    required property int index
    property int cardIndex: index
    property real baseWidth: OverviewState.cardWidth
    property real baseHeight: OverviewState.cardHeight

    readonly property bool isFocused: Hypr.focusedWorkspace?.id === modelData?.id
    readonly property bool isActiveOnMonitor: monitor?.activeWorkspace?.id === modelData?.id
    readonly property var toplevels: OverviewState.getToplevelsForWorkspace(modelData?.id ?? 0)
    property bool selected: false

    signal clicked
    signal closeRequested

    implicitWidth: baseWidth
    implicitHeight: baseHeight + 40

    scale: hoverHandler.hovered || root.selected ? 1.025 : (root.isFocused ? 1.01 : 1.0)

    Behavior on scale {
        Anim {}
    }

    DropArea {
        id: dropArea

        anchors.fill: parent
        keys: ["window"]
        onDropped: drop => {
            if (!drop.source || !root.modelData)
                return;
            const mon = root.monitor;
            const monX = mon?.x ?? 0;
            const monY = mon?.y ?? 0;
            const monW = (mon?.width && mon.width > 0) ? mon.width : 1920;
            const monH = (mon?.height && mon.height > 0) ? mon.height : 1080;
            const local = OverviewState.dragHasPosition ? innerViewport.mapFromItem(null, OverviewState.dragGlobalX - monX, OverviewState.dragGlobalY - monY) : innerViewport.mapFromItem(dropArea, drop.x, drop.y);
            const winSize = drop.source.lastIpcObject?.size ?? []; // qmllint disable missing-property
            if (innerViewport.width <= 0 || innerViewport.height <= 0 || winSize.length < 2 || winSize[0] <= 0 || winSize[1] <= 0) {
                OverviewState.moveWindowToWorkspace(drop.source, root.modelData.id);
                return;
            }
            const at = drop.source.lastIpcObject?.at ?? [monX, monY]; // qmllint disable missing-property
            const targetX = Math.max(0, Math.min(innerViewport.width - 20, (at[0] - monX) / monW * innerViewport.width));
            const targetY = Math.max(0, Math.min(innerViewport.height - 20, (at[1] - monY) / monH * innerViewport.height));
            const previewW = Math.max(36, Math.min(innerViewport.width - targetX, winSize[0] / monW * innerViewport.width));
            const previewH = Math.max(28, Math.min(innerViewport.height - targetY, winSize[1] / monH * innerViewport.height));
            const left = local.x - OverviewState.windowDragOffsetX * previewW;
            const top = local.y - OverviewState.windowDragOffsetY * previewH;
            let screenX = monX + left / innerViewport.width * monW;
            let screenY = monY + top / innerViewport.height * monH;
            screenX = Math.max(monX, Math.min(Math.max(monX, monX + monW - winSize[0]), screenX));
            screenY = Math.max(monY, Math.min(Math.max(monY, monY + monH - winSize[1]), screenY));
            const dropX = monX + local.x / innerViewport.width * monW;
            const dropY = monY + local.y / innerViewport.height * monH;
            OverviewState.moveWindowToWorkspaceAt(drop.source, root.modelData.id, Math.round(screenX), Math.round(screenY), Math.round(dropX), Math.round(dropY));
            Hyprland.refreshToplevels();
            Hyprland.refreshWorkspaces();
            OverviewState.previewRefreshRequested();
        }
    }

    // Top Card Header
    Row {
        id: header

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Tokens.padding.extraSmall
        height: Math.ceil(implicitHeight)
        spacing: Tokens.spacing.small

        // Workspace number badge
        StyledRect {
            implicitWidth: 24
            implicitHeight: 24
            radius: Tokens.rounding.full
            color: root.isFocused ? Colours.palette.m3primary : Colours.palette.m3surfaceContainerHigh
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                anchors.centerIn: parent
                text: root.modelData?.id ?? ""
                font: Tokens.font.label.builders.medium.weight(Font.Bold).build()
                color: root.isFocused ? Colours.palette.m3onPrimary : Colours.palette.m3onSurface
            }
        }

        // Workspace Name
        StyledText {
            text: root.modelData?.name ?? Tr.tr("Workspace")
            font: Tokens.font.body.builders.large.weight(Font.DemiBold).build()
            color: root.isFocused ? Colours.palette.m3primary : Colours.palette.m3onSurface
            anchors.verticalCenter: parent.verticalCenter
        }

        // Focused / Active Status Pill inside Header
        StyledRect {
            implicitWidth: statusText.implicitWidth + 14
            implicitHeight: Math.max(20, statusText.implicitHeight + 4)
            radius: Tokens.rounding.full
            visible: root.isFocused || root.isActiveOnMonitor
            color: root.isFocused ? Colours.palette.m3primaryContainer : Colours.palette.m3surfaceContainerHigh
            border.width: 1
            border.color: root.isFocused ? Colours.palette.m3primary : Colours.palette.m3outlineVariant
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                id: statusText

                anchors.centerIn: parent
                text: root.isFocused ? Tr.tr("Focused") : Tr.tr("Active")
                font: Tokens.font.label.builders.medium.weight(Font.Bold).build()
                color: root.isFocused ? Colours.palette.m3onPrimaryContainer : Colours.palette.m3onSurfaceVariant
            }
        }

        Item {
            implicitWidth: 1
            implicitHeight: 1
            width: Math.max(1, header.width - (parent.children[0].width + parent.children[1].width + (parent.children[2].visible ? parent.children[2].width : 0) + parent.children[4].width + Tokens.spacing.small * 5))
        }

        // Window count badge
        Row {
            spacing: Tokens.spacing.extraSmall
            anchors.verticalCenter: parent.verticalCenter

            StyledText {
                text: root.toplevels.length
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }

            MaterialIcon {
                text: "filter_none"
                fontStyle: Tokens.font.icon.small
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    MouseArea {
        anchors.fill: header
        cursorShape: Qt.PointingHandCursor
        onClicked: root.clicked()
    }

    // Main Card Body (16:9 Screen Preview Area) with rounded clipping
    StyledRect {
        id: cardBody

        anchors.top: header.bottom
        anchors.topMargin: Tokens.padding.extraSmall
        anchors.left: parent.left
        anchors.right: parent.right
        height: root.baseHeight
        radius: Tokens.rounding.large

        color: Colours.layer(Colours.palette.m3surfaceContainer, 0)
        border.width: root.isFocused ? 2 : (hoverHandler.hovered || root.selected || dropArea.containsDrag ? 1.5 : 1)
        border.color: root.isFocused ? Colours.palette.m3primary : (dropArea.containsDrag ? Colours.palette.m3tertiary : (hoverHandler.hovered || root.selected ? Colours.palette.m3outline : Colours.palette.m3outlineVariant))

        Behavior on border.color {
            CAnim {}
        }
        Behavior on border.width {
            Anim {}
        }

        // Below the preview so miniature windows receive clicks and drags; empty areas
        // fall through to this layer and select the workspace.
        StateLayer {
            id: stateLayer

            anchors.fill: parent
            radius: Tokens.rounding.large
            onClicked: root.clicked()
        }

        // Curved Content Wrapper
        ClippingWrapperRectangle {
            anchors.fill: parent
            anchors.margins: 1
            color: "transparent"
            radius: Tokens.rounding.large

            Item {
                anchors.fill: parent

                // Desktop background inside the workspace preview. CachingImage keeps
                // the decoded card-sized wallpaper in the shared cache so it is ready
                // when the overview opens, instead of decoding the full wallpaper here.
                CachingImage {
                    id: wallPreview

                    anchors.fill: parent
                    path: Wallpapers.getThumbnailPath(Wallpapers.current)
                    opacity: 0.35
                }

                // Miniature windows viewport
                Item {
                    id: innerViewport

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.extraSmall

                    Repeater {
                        model: root.toplevels

                        MiniWindow {
                            monitor: root.monitor
                            cardWidth: innerViewport.width
                            cardHeight: innerViewport.height
                            onCloseRequested: root.closeRequested()
                        }
                    }
                }
            }
        }

        HoverHandler {
            id: hoverHandler
        }
    }
}
