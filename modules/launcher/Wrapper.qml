pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether.Config
import qs.components
import qs.components.effects

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property var panels

    readonly property bool shouldBeActive: screenState.launcher && Config.launcher.enabled

    readonly property real maxHeight: {
        let max = screen.height - Config.border.thickness * 2 + Tokens.padding.extraLarge;
        if (screenState.dashboard)
            max -= panels.dashboard.nonAnimHeight;
        return max;
    }

    property real offsetScale: shouldBeActive ? 0 : 1

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            implicitHeight = Qt.binding(() => content.implicitHeight);
        else
            implicitHeight = implicitHeight; // Break binding during close anim
    }

    clip: Config.bar.position === "bottom"
    visible: offsetScale < 1
    anchors.bottomMargin: (Config.bar.position === "bottom" ? 0 : -implicitHeight - 5) * offsetScale
    height: Config.bar.position === "bottom" ? implicitHeight * (1 - offsetScale) : implicitHeight
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 630 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    // Slide this panel as one rasterised texture instead of re-rasterising its text every
    // frame; see T67.
    layer.enabled: true
    layer.smooth: true
    layer.effect: BicubicLayer {}

    Behavior on offsetScale {
        Anim {}
    }

    Item {
        id: content

        property var item: null
        property var component: null
        property ScreenState screenState: root.screenState
        property var panels: root.panels
        property real maxHeight: root.maxHeight
        property bool active: root.shouldBeActive || root.visible

        function load(): void {
            if (item)
                return;
            if (!component)
                component = Qt.createComponent("Content.qml");
            if (component.status !== Component.Ready) {
                console.warn("Failed to load launcher content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                screenState: content.screenState,
                panels: content.panels,
                maxHeight: content.maxHeight
            });
            item.maxHeight = Qt.binding(() => content.maxHeight);
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
        }

        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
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
    }

    Timer {
        interval: 300
        running: Config.launcher.enabled
        onTriggered: content.load()
    }
}
