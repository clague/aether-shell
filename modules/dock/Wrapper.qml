pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether.Config
import qs.components

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property var panels

    // The variant gate. With MiDnight's dock selected this never becomes true, so the panel
    // stays slid off-screen and every binding that reads offsetScale sees 1.
    readonly property bool shouldBeActive: screenState.dock && Config.dock.enabled && GlobalConfig.aether.variants.dock === AetherVariant.Op

    property real offsetScale: shouldBeActive ? 0 : 1
    readonly property real openScale: Math.max(0.8, 1 - 0.14 * offsetScale)
    property bool editMode: false
    property bool contextMenuOpen: false
    property real contextMenuHeight: 0

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            implicitHeight = Qt.binding(() => content.implicitHeight);
        else
            implicitHeight = implicitHeight; // Break binding during close anim
    }

    visible: offsetScale < 1
    anchors.bottomMargin: (-implicitHeight * openScale - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 300 // Fallback
    width: implicitWidth
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Item {
        id: content

        property var item: null
        property var component: null
        property ScreenState screenState: root.screenState
        property var panels: root.panels
        property bool active: root.shouldBeActive || root.visible

        function load(): void {
            if (item)
                return;
            if (!component)
                component = Qt.createComponent("Content.qml");
            if (component.status !== Component.Ready) {
                console.warn("Failed to load dock content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                screenState: content.screenState,
                panels: content.panels,
                editMode: root.editMode
            });
            item.editMode = Qt.binding(() => root.editMode);
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
        }

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        transformOrigin: Item.Bottom
        scale: root.openScale
        implicitWidth: item ? item.implicitWidth : 0
        implicitHeight: item ? item.implicitHeight : 0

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

        Connections {
            function onEditModeChanged() {
                if (content.item)
                    root.editMode = content.item.editMode;
            }

            function onContextMenuOpenChanged() {
                if (content.item)
                    root.contextMenuOpen = content.item.contextMenuOpen;
            }

            function onContextMenuHeightChanged() {
                if (content.item)
                    root.contextMenuHeight = content.item.contextMenuHeight;
            }

            target: content.item
        }
    }

    Timer {
        interval: 900
        running: Config.dock.enabled && GlobalConfig.aether.variants.dock === AetherVariant.Op
        onTriggered: content.load()
    }
}
