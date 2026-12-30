pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import Aether.Config
import Aether.I18n
import qs.components
import qs.services
import qs.modules.overview

Item {
    id: root

    required property HyprlandMonitor monitor

    readonly property var specialWorkspaces: OverviewState.getSpecialWorkspaces()
    readonly property real cardWidth: OverviewState.cardWidth
    readonly property real cardSpacing: Tokens.spacing.large
    readonly property real sidePadding: Math.round(Math.max(Tokens.padding.large, (root.width - cardWidth) / 2))
    readonly property int selectedIndex: root.specialWorkspaces.length > 0 ? Math.max(0, Math.min(root.specialWorkspaces.length - 1, OverviewState.selectedSpecialIndex)) : 0
    property bool animationsReady: false

    signal closeRequested

    function clampSelection(): void {
        const count = root.specialWorkspaces.length;
        if (count === 0)
            return;
        if (OverviewState.selectedSpecialIndex < 0 || OverviewState.selectedSpecialIndex >= count) {
            const activeName = root.monitor?.lastIpcObject.specialWorkspace?.name ?? "";
            const clean = activeName.startsWith("special:") ? activeName.slice("special:".length) : activeName;
            const idx = root.specialWorkspaces.findIndex(w => w && (w.name === activeName || w.name === `special:${clean}`));
            OverviewState.selectedSpecialIndex = idx >= 0 ? idx : 0;
        }
    }

    function selectIndex(index: int): bool {
        const count = root.specialWorkspaces.length;
        if (count === 0)
            return false;
        const target = Math.max(0, Math.min(count - 1, index));
        if (OverviewState.selectedSpecialIndex === target)
            return false;
        OverviewState.selectedSpecialIndex = target;
        return true;
    }

    function stepSelection(steps: int): bool {
        return root.selectIndex(root.selectedIndex - steps);
    }

    function moveSelection(dx: int, dy: int): bool {
        if (dx === 0 && dy === 0)
            return false;
        return root.selectIndex(root.selectedIndex + (dx !== 0 ? dx : dy));
    }

    function centerSelected(): void {
        const step = root.cardWidth + root.cardSpacing;
        flickable.contentX = Math.round(root.selectedIndex * step);
    }

    implicitWidth: parent.width
    implicitHeight: OverviewState.cardHeight + 40 + Tokens.padding.large * 2

    Component.onCompleted: {
        root.clampSelection();
        Qt.callLater(() => {
            root.centerSelected();
            root.animationsReady = true;
        });
    }

    onSelectedIndexChanged: root.centerSelected()
    onSpecialWorkspacesChanged: {
        root.clampSelection();
        root.centerSelected();
    }

    Flickable {
        id: flickable

        anchors.fill: parent
        contentWidth: row.implicitWidth + root.sidePadding * 2
        contentHeight: height
        clip: true
        interactive: false
        flickableDirection: Flickable.HorizontalFlick
        boundsBehavior: Flickable.StopAtBounds
        visible: root.specialWorkspaces.length > 0

        Behavior on contentX {
            enabled: root.animationsReady

            NumberAnimation {
                duration: 220
                easing.type: Easing.OutCubic
            }
        }

        Item {
            id: container

            width: flickable.contentWidth
            height: flickable.height

            Row {
                id: row

                x: root.sidePadding
                y: Math.round((parent.height - height) / 2)
                spacing: root.cardSpacing

                Repeater {
                    model: root.specialWorkspaces

                    WorkspaceCard {
                        baseWidth: root.cardWidth
                        monitor: root.monitor
                        selected: index === root.selectedIndex

                        onClicked: {
                            OverviewState.toggleSpecialWorkspace(modelData.name, () => root.closeRequested());
                        }
                        onCloseRequested: root.closeRequested()
                    }
                }
            }
        }
    }

    // Empty State if no scratchpads exist
    Column {
        anchors.centerIn: parent
        spacing: Tokens.spacing.medium
        visible: root.specialWorkspaces.length === 0

        StyledRect {
            implicitWidth: 64
            implicitHeight: 64
            radius: Tokens.rounding.full
            color: Colours.palette.m3surfaceContainerHigh
            anchors.horizontalCenter: parent.horizontalCenter

            MaterialIcon {
                anchors.centerIn: parent
                text: "view_compact"
                fontStyle: Tokens.font.icon.extraLarge
                color: Colours.palette.m3onSurfaceVariant
            }
        }

        StyledText {
            text: Tr.tr("No Active Scratchpads")
            font: Tokens.font.title.builders.large.weight(Font.DemiBold).build()
            color: Colours.palette.m3onSurface
            anchors.horizontalCenter: parent.horizontalCenter
        }

        StyledText {
            text: Tr.tr("Use 'special:<name>' workspaces to manage background scratchpad windows")
            font: Tokens.font.body.medium
            color: Colours.palette.m3onSurfaceVariant
            anchors.horizontalCenter: parent.horizontalCenter
        }
    }
}
