pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Aether
import qs.components.containers
import qs.services

// The screenshot editor's host. The CLI or the picker writes the capture to a file and calls
// `screenshoteditor openOn <path> <screen>`; the window is created on that screen only, so a
// multi-monitor setup does not decode the same capture once per output.
Scope {
    LazyLoader {
        id: loader

        property string imagePath: ""
        property string screenName: ""

        readonly property ShellScreen target: Screens.screens.find(s => s.name === loader.screenName) ?? Screens.screens.find(s => s.name === Hypr.focusedMonitor?.name) ?? Screens.screens[0] ?? null // qmllint disable redundant-optional-chaining

        active: false

        StyledWindow {
            screen: loader.target
            name: "screenshot-editor"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.exclusionMode: ExclusionMode.Ignore
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

            anchors.top: true
            anchors.bottom: true
            anchors.left: true
            anchors.right: true

            Item {
                id: surfaceHost

                property var surface: null
                property var surfaceComponent: null

                function loadSurface(): void {
                    if (surface)
                        return;
                    if (!surfaceComponent)
                        surfaceComponent = Qt.createComponent("Surface.qml");
                    if (surfaceComponent.status !== Component.Ready) {
                        console.warn("Failed to load screenshot editor surface:", surfaceComponent.errorString());
                        return;
                    }
                    surface = surfaceComponent.createObject(surfaceHost, {
                        imagePath: loader.imagePath
                    });
                    surface.width = Qt.binding(() => surfaceHost.width);
                    surface.height = Qt.binding(() => surfaceHost.height);
                }

                anchors.fill: parent

                Component.onCompleted: loadSurface()

                Connections {
                    function onClosed() {
                        loader.active = false;
                        CUtils.trimMemory();
                    }

                    target: surfaceHost.surface
                }
            }
        }
    }

    IpcHandler {
        function open(path: string): void {
            openOn(path, "");
        }

        function openOn(path: string, screen: string): void {
            loader.imagePath = path;
            loader.screenName = screen;
            loader.active = true;
        }

        function close(): void {
            if (loader.active) {
                loader.active = false;
                CUtils.trimMemory();
            }
        }

        target: "screenshoteditor"
    }
}
