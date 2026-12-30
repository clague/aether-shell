pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether
import Aether.Config
import Aether.I18n
import qs.components

Item {
    id: root

    required property ScreenState screenState
    required property var openFacePicker
    property bool panelVisible: true
    property bool panelOpen: true
    property bool preloadNeighbors: false
    property var warmTabs: ({})

    readonly property var dashboardTabs: {
        const allTabs = [
            {
                component: dashComponent,
                iconName: "dashboard",
                text: Tr.tr("Dashboard"),
                enabled: Config.dashboard.showDashboard
            },
            {
                component: mediaComponent,
                iconName: "queue_music",
                text: Tr.tr("Media"),
                enabled: Config.dashboard.showMedia
            },
            {
                component: performanceComponent,
                iconName: "speed",
                text: Tr.tr("Performance"),
                enabled: Config.dashboard.showPerformance
            },
            {
                component: weatherComponent,
                iconName: "cloud",
                text: Tr.tr("Weather"),
                enabled: Config.dashboard.showWeather
            },
            {
                component: terminalComponent,
                iconName: "terminal",
                text: Tr.tr("Terminal"),
                enabled: Config.dashboard.showTerminal
            }
        ];
        return allTabs.filter(tab => tab.enabled);
    }

    readonly property real nonAnimWidth: dashboardTabs.length > 0 ? view.implicitWidth + viewWrapper.anchors.margins * 2 : 0
    readonly property real nonAnimHeight: dashboardTabs.length > 0 ? tabs.implicitHeight + tabs.anchors.topMargin + view.implicitHeight + viewWrapper.anchors.margins * 2 : 0

    function markTabsWarm(indices: var): void {
        let changed = false;
        const next = Object.assign({}, warmTabs);
        for (let i = 0; i < indices.length; i++) {
            const idx = indices[i];
            if (idx >= 0 && idx < dashboardTabs.length && !next[idx]) {
                next[idx] = true;
                changed = true;
            }
        }
        if (changed)
            warmTabs = next;
    }

    onPanelVisibleChanged: {
        if (panelVisible) {
            cleanupTimer.stop();
            markTabsWarm([view.currentIndex]);
        } else if (!panelOpen) {
            preloadTimer.stop();
            cleanupTimer.restart();
        }
    }

    onPanelOpenChanged: {
        if (panelOpen) {
            cleanupTimer.stop();
            preloadTimer.restart();
        } else {
            preloadTimer.stop();
            if (!panelVisible)
                cleanupTimer.restart();
        }
    }

    Component.onCompleted: {
        if (panelOpen)
            preloadTimer.restart();
    }

    implicitWidth: nonAnimWidth
    implicitHeight: nonAnimHeight

    Timer {
        id: preloadTimer

        interval: 220
        running: false
        onTriggered: root.preloadNeighbors = true
    }

    Timer {
        id: cleanupTimer

        interval: 350
        running: false
        onTriggered: {
            if (!root.panelVisible && !root.panelOpen) {
                root.preloadNeighbors = false;
                root.warmTabs = ({});
            }
        }
    }

    Connections {
        function onHoveredTabChanged(): void {
            if (root.panelVisible && tabs.hoveredTab >= 0)
                root.markTabsWarm([tabs.hoveredTab]);
        }

        target: tabs
    }

    Tabs {
        id: tabs

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.topMargin: CUtils.clamp(anchors.margins - Config.border.thickness, 0, anchors.margins)
        anchors.margins: Tokens.padding.large

        nonAnimWidth: root.nonAnimWidth - anchors.margins * 2
        screenState: root.screenState
        tabs: root.dashboardTabs
    }

    ClipRect {
        id: viewWrapper

        anchors.top: tabs.bottom
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Tokens.padding.large

        radius: Tokens.rounding.large
        color: "transparent"

        Anim {
            id: contentXAnim

            target: view
            property: "contentX"
        }

        Flickable {
            id: view

            readonly property int currentIndex: Math.min(root.screenState.dashboardTab, repeater.count - 1)

            readonly property Item currentItem: {
                CUtils.dependency(repeater.count); // Trigger update on count change
                return repeater.itemAt(currentIndex);
            }

            property real lastValidImplicitWidth: 0
            property real lastValidImplicitHeight: 0
            property real lastValidContentX: 0
            property Item trackedItem: null
            property real trackedItemX: 0
            property int trackedIndex: -1

            function syncContentX(animate: bool): void {
                if (!currentItem || moving)
                    return;
                trackedItemX = currentItem.x;
                if (animate) {
                    contentXAnim.stop();
                    contentXAnim.from = contentX;
                    contentXAnim.to = currentItem.x;
                    contentXAnim.start();
                } else {
                    contentXAnim.stop();
                    contentX = currentItem.x;
                    lastValidContentX = contentX;
                }
            }

            onCurrentItemChanged: {
                if (!currentItem)
                    return;
                if (!trackedItem) {
                    if (root.panelVisible)
                        root.markTabsWarm([currentIndex]);
                    trackedItem = currentItem;
                    trackedIndex = currentIndex;
                    syncContentX(false);
                } else if (trackedItem !== currentItem) {
                    const oldItem = trackedItem;
                    const oldXBefore = trackedItemX;
                    const oldIdx = trackedIndex;
                    if (root.panelVisible) {
                        const toWarm = [oldIdx, currentIndex];
                        if (root.preloadNeighbors)
                            toWarm.push(currentIndex - 1, currentIndex + 1);
                        root.markTabsWarm(toWarm);
                        if (preloadTimer.running)
                            preloadTimer.restart();
                    }
                    const shift = oldItem.x - oldXBefore;
                    if (Math.abs(shift) >= 0.5 && !moving)
                        contentX += shift;
                    trackedItem = currentItem;
                    trackedIndex = currentIndex;
                    syncContentX(true);
                }
            }

            anchors.fill: parent

            flickableDirection: Flickable.HorizontalFlick
            leftMargin: contentXAnim.running ? 300 : 0
            rightMargin: contentXAnim.running ? 300 : 0
            implicitWidth: (currentItem && currentItem.implicitWidth > 0) ? currentItem.implicitWidth : lastValidImplicitWidth

            onImplicitWidthChanged: {
                if (currentItem && currentItem.implicitWidth > 0)
                    lastValidImplicitWidth = currentItem.implicitWidth;
            }

            implicitHeight: (currentItem && currentItem.implicitHeight > 0) ? currentItem.implicitHeight : lastValidImplicitHeight

            onImplicitHeightChanged: {
                if (currentItem && currentItem.implicitHeight > 0)
                    lastValidImplicitHeight = currentItem.implicitHeight;
            }

            contentWidth: row.implicitWidth
            contentHeight: row.implicitHeight

            onContentXChanged: {
                if (currentItem && !moving) {
                    lastValidContentX = contentX;
                }

                if (!moving || !currentItem)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 2)
                    root.screenState.dashboardTab = Math.min(root.screenState.dashboardTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 2)
                    root.screenState.dashboardTab = Math.max(root.screenState.dashboardTab - 1, 0);
            }

            onDragEnded: {
                if (!currentItem)
                    return;

                const x = contentX - currentItem.x;
                if (x > currentItem.implicitWidth / 10)
                    root.screenState.dashboardTab = Math.min(root.screenState.dashboardTab + 1, tabs.count - 1);
                else if (x < -currentItem.implicitWidth / 10)
                    root.screenState.dashboardTab = Math.max(root.screenState.dashboardTab - 1, 0);
                else
                    syncContentX(true);
            }

            Connections {
                function onXChanged(): void {
                    if (!view.currentItem)
                        return;
                    const newX = view.currentItem.x;
                    const delta = newX - view.trackedItemX;
                    view.trackedItemX = newX;
                    if (Math.abs(delta) < 0.5 || view.moving)
                        return;
                    if (contentXAnim.running) {
                        contentXAnim.stop();
                        view.contentX += delta;
                        contentXAnim.from = view.contentX;
                        contentXAnim.to = newX;
                        contentXAnim.start();
                    } else {
                        view.contentX = newX;
                        view.lastValidContentX = newX;
                    }
                }

                target: view.currentItem
            }

            Item {
                id: row

                implicitWidth: {
                    CUtils.dependency(repeater.count);
                    let maxRight = 0;
                    for (let i = 0; i < repeater.count; i++) {
                        const it = repeater.itemAt(i);
                        if (it && it.width > 0)
                            maxRight = Math.max(maxRight, it.x + it.width);
                    }
                    return maxRight;
                }
                implicitHeight: {
                    CUtils.dependency(repeater.count);
                    let maxH = 0;
                    for (let i = 0; i < repeater.count; i++) {
                        const it = repeater.itemAt(i);
                        if (it && it.height > 0)
                            maxH = Math.max(maxH, it.height);
                    }
                    return maxH;
                }

                Repeater {
                    id: repeater

                    model: ScriptModel {
                        values: root.dashboardTabs
                    }

                    onCountChanged: {
                        if (root.screenState.dashboardTab >= count)
                            root.screenState.dashboardTab = Math.max(0, count - 1);
                    }

                    delegate: Loader {
                        id: paneLoader

                        required property int index
                        required property var modelData

                        readonly property Item prevLoader: {
                            CUtils.dependency(repeater.count);
                            return index > 0 ? repeater.itemAt(index - 1) : null;
                        }
                        readonly property real paneWidth: active ? ((item as Item)?.implicitWidth ?? 0) : 0
                        readonly property real paneHeight: active ? ((item as Item)?.implicitHeight ?? 0) : 0

                        x: prevLoader ? prevLoader.x + (prevLoader.width > 0 ? prevLoader.width + 5 : 0) : 0
                        width: paneWidth
                        height: paneHeight
                        visible: active && (index === view.currentIndex || contentXAnim.running || view.moving || view.dragging)
                        sourceComponent: modelData.component

                        // Keep the current tab resident for instant open; load adjacent and
                        // hovered tabs synchronously while open and keep them warm until close.
                        active: index === view.currentIndex || (root.panelVisible && (!!root.warmTabs[index] || (root.preloadNeighbors && Math.abs(index - view.currentIndex) <= 1)))
                    }
                }
            }

            Component {
                id: dashComponent

                Dash {
                    screenState: root.screenState
                    openFacePicker: root.openFacePicker
                }
            }

            Component {
                id: mediaComponent

                Media {
                    screenState: root.screenState
                }
            }

            Component {
                id: performanceComponent

                Performance {}
            }

            Component {
                id: weatherComponent

                WeatherTab {}
            }

            Component {
                id: terminalComponent

                TerminalTab {}
            }
        }
    }

    Behavior on implicitWidth {
        Anim {}
    }

    Behavior on implicitHeight {
        Anim {}
    }
}
