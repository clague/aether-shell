pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether
import Aether.Config
import qs.components
import qs.components.effects
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property bool sidebarOrSessionVisible

    property bool hovered
    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(root.screen)
    readonly property bool shouldBeActive: screenState.osd && Config.osd.enabled && !(screenState.utilities && Config.utilities.enabled)
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarOrSessionVisible ? 12 : 0

    property real volume
    property bool muted
    property real sourceVolume
    property bool sourceMuted
    property real brightness

    function show(): void {
        screenState.osd = true;
        timer.restart();
    }

    Component.onCompleted: {
        volume = Audio.volume;
        muted = Audio.muted;
        sourceVolume = Audio.sourceVolume;
        sourceMuted = Audio.sourceMuted;
        brightness = root.monitor?.brightness ?? 0;
    }

    visible: offsetScale < 1
    anchors.leftMargin: Config.bar.position === "right" ? (-implicitWidth - 5 - sidebarOffset) * offsetScale : 0
    anchors.rightMargin: Config.bar.position !== "right" ? (-implicitWidth - 5 - sidebarOffset) * offsetScale : 0
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight
    opacity: 1 - offsetScale

    // Slide this panel as one rasterised texture instead of re-rasterising its text every
    // frame; see T67.
    layer.enabled: visible
    layer.smooth: true
    layer.effect: BicubicLayer {}

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        function onMutedChanged(): void {
            root.show();
            root.muted = Audio.muted;
        }

        function onVolumeChanged(): void {
            root.show();
            root.volume = Audio.volume;
        }

        function onSourceMutedChanged(): void {
            root.show();
            root.sourceMuted = Audio.sourceMuted;
        }

        function onSourceVolumeChanged(): void {
            root.show();
            root.sourceVolume = Audio.sourceVolume;
        }

        target: Audio
    }

    Connections {
        function onBrightnessChanged(): void {
            root.show();
            root.brightness = root.monitor?.brightness ?? 0;
        }

        target: root.monitor
    }

    Timer {
        id: timer

        interval: root.Config.osd.hideDelay
        onTriggered: {
            if (!root.hovered)
                root.screenState.osd = false;
        }
    }

    Item {
        id: content

        property var item: null
        property var component: null
        property Brightness.Monitor monitor: root.monitor
        property ScreenState screenState: root.screenState
        property real volume: root.volume
        property bool muted: root.muted
        property real sourceVolume: root.sourceVolume
        property bool sourceMuted: root.sourceMuted
        property real brightness: root.brightness
        property bool active: root.shouldBeActive || root.visible

        function ensureComponent(): void {
            if (!component)
                component = Qt.createComponent("Content.qml");
        }

        function load(): void {
            if (item)
                return;
            ensureComponent();
            if (component.status !== Component.Ready) {
                console.warn("Failed to load osd content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                monitor: content.monitor,
                screenState: content.screenState,
                volume: content.volume,
                muted: content.muted,
                sourceVolume: content.sourceVolume,
                sourceMuted: content.sourceMuted,
                brightness: content.brightness
            });
            item.monitor = Qt.binding(() => content.monitor);
            item.volume = Qt.binding(() => content.volume);
            item.muted = Qt.binding(() => content.muted);
            item.sourceVolume = Qt.binding(() => content.sourceVolume);
            item.sourceMuted = Qt.binding(() => content.sourceMuted);
            item.brightness = Qt.binding(() => content.brightness);
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
            component = null;
            CUtils.trimMemory();
        }

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left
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
}
