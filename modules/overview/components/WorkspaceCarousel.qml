pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Hyprland
import Aether.Config
import qs.services
import qs.modules.overview

Item {
    id: root

    required property HyprlandMonitor monitor

    readonly property var workspaces: OverviewState.getNormalWorkspaces(monitor)
    readonly property real cardWidth: OverviewState.cardWidth
    readonly property real cardHeight: OverviewState.cardHeight
    readonly property real cardSpacing: Tokens.spacing.large
    readonly property real rowHeight: cardHeight + 40
    // Bigger thumbnails, wrapped into rows instead of one long horizontal strip.
    readonly property int maxColumns: Math.max(1, Math.min(4, Math.floor((root.width - Tokens.padding.large * 2 + cardSpacing) / (cardWidth + cardSpacing))))
    readonly property int columns: {
        const count = root.workspaces.length;
        if (count <= 0)
            return 1;
        const limit = count <= 2 ? count : (count <= 4 ? 2 : (count <= 8 ? 3 : 4));
        return Math.max(1, Math.min(limit, root.maxColumns));
    }
    readonly property int rowCount: root.workspaces.length > 0 ? Math.ceil(root.workspaces.length / root.columns) : 0
    readonly property real rowWidth: root.columns * (cardWidth + cardSpacing) - cardSpacing
    readonly property int selectedIndex: root.workspaces.length > 0 ? Math.max(0, Math.min(root.workspaces.length - 1, OverviewState.selectedCardIndex)) : 0
    readonly property int selectedRow: Math.floor(root.selectedIndex / root.columns)
    readonly property int selectedColumn: root.selectedIndex % root.columns
    readonly property real selectedCardCenterX: {
        const rowStart = root.selectedRow * root.columns;
        const rowCards = Math.min(root.columns, root.workspaces.length - rowStart);
        const rowContentWidth = rowCards * root.cardWidth + Math.max(0, rowCards - 1) * root.cardSpacing;
        const rowOffset = (root.rowWidth - rowContentWidth) / 2;
        return rowOffset + root.selectedColumn * (root.cardWidth + root.cardSpacing) + root.cardWidth / 2;
    }
    readonly property real selectedCardCenterY: root.selectedRow * (root.rowHeight + root.cardSpacing) + root.rowHeight / 2
    property bool animationsReady: false

    signal closeRequested

    function clampSelection(): void {
        const count = root.workspaces.length;
        if (count === 0)
            return;
        if (OverviewState.selectedCardIndex < 0 || OverviewState.selectedCardIndex >= count) {
            const focusedId = Hypr.focusedWorkspace?.id;
            const idx = root.workspaces.findIndex(w => w && w.id === focusedId);
            OverviewState.selectedCardIndex = idx >= 0 ? idx : 0;
        }
    }

    function selectIndex(index: int): bool {
        const count = root.workspaces.length;
        if (count === 0)
            return false;
        const target = Math.max(0, Math.min(count - 1, index));
        if (OverviewState.selectedCardIndex === target)
            return false;
        OverviewState.selectedCardIndex = target;
        return true;
    }

    function stepSelection(steps: int): bool {
        return root.selectIndex(root.selectedIndex - steps);
    }

    function moveSelection(dx: int, dy: int): bool {
        if (dx === 0 && dy === 0)
            return false;
        return root.selectIndex(root.selectedIndex + (dy !== 0 ? dy * root.columns : dx));
    }

    function workspaceOccupied(wsId: int): bool {
        if (Hypr.toplevels.values.some(t => t && t.workspace && t.workspace.id === wsId))
            return true;
        const monId = root.monitor?.id ?? -1;
        return Hypr.workspaces.values.some(w => {
            if (!w || w.id !== wsId || (w.name ?? "").startsWith("special:"))
                return false;
            return monId >= 0 && w.monitor && w.monitor.id !== monId;
        });
    }

    function edgeWorkspaceId(direction: int): int {
        const ids = root.workspaces.map(w => w.id).filter(id => id > 0);
        if (ids.length === 0)
            return 1;
        if (direction > 0) {
            let id = Math.max(...ids) + 1;
            while (root.workspaceOccupied(id))
                id++;
            return id;
        }
        let id = Math.min(...ids) - 1;
        while (id >= 1 && root.workspaceOccupied(id))
            id--;
        return id >= 1 ? id : -1;
    }

    function moveToEdgeWorkspace(source: var, direction: int): void {
        if (!source)
            return;
        const target = root.edgeWorkspaceId(direction);
        if (target >= 1)
            OverviewState.moveWindowToWorkspace(source, target);
    }

    function armAnimations(): void {
        if (root.animationsReady || root.width <= 0 || root.height <= 0)
            return;
        Qt.callLater(() => {
            if (root.width > 0 && root.height > 0)
                root.animationsReady = true;
        });
    }

    Component.onCompleted: {
        root.clampSelection();
        root.armAnimations();
    }

    onWidthChanged: root.armAnimations()
    onHeightChanged: root.armAnimations()
    onWorkspacesChanged: root.clampSelection()

    Item {
        id: viewport

        anchors.fill: parent
        clip: true

        Item {
            id: container

            anchors.fill: parent

            Column {
                id: gridColumn

                x: Math.round(root.width / 2 - root.selectedCardCenterX)
                y: Math.round(root.height / 2 - root.selectedCardCenterY)
                width: root.rowWidth
                height: implicitHeight
                spacing: root.cardSpacing

                Behavior on x {
                    enabled: root.animationsReady

                    NumberAnimation {
                        duration: 180
                        easing.type: Easing.OutCubic
                    }
                }
                Behavior on y {
                    enabled: root.animationsReady

                    NumberAnimation {
                        duration: 180
                        easing.type: Easing.OutCubic
                    }
                }

                Repeater {
                    model: root.rowCount

                    Item {
                        id: rowHost

                        required property int index
                        readonly property int startIndex: this.index * root.columns
                        readonly property var rowWorkspaces: root.workspaces.slice(startIndex, startIndex + root.columns)

                        width: root.rowWidth
                        height: root.rowHeight

                        Row {
                            anchors.horizontalCenter: parent.horizontalCenter
                            spacing: root.cardSpacing

                            Repeater {
                                model: rowHost.rowWorkspaces

                                WorkspaceCard {
                                    baseWidth: root.cardWidth
                                    monitor: root.monitor
                                    cardIndex: rowHost.startIndex + index
                                    selected: rowHost.startIndex + index === root.selectedIndex

                                    onClicked: {
                                        OverviewState.focusWorkspace(modelData.id, () => root.closeRequested());
                                    }
                                    onCloseRequested: root.closeRequested()
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Detach a window onto an empty workspace on either side of the grid.
    DropArea {
        x: 0
        y: 0
        width: Math.max(0, gridColumn.x)
        height: root.height
        keys: ["window"]
        onDropped: drop => root.moveToEdgeWorkspace(drop.source, -1)
    }

    DropArea {
        x: gridColumn.x + gridColumn.width
        y: 0
        width: Math.max(0, root.width - x)
        height: root.height
        keys: ["window"]
        onDropped: drop => root.moveToEdgeWorkspace(drop.source, 1)
    }
}
