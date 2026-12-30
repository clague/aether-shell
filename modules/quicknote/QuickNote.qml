pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Aether
import qs.components
import qs.components.containers
import qs.services

Scope {
    id: root

    Variants {
        model: Screens.screens

        Scope {
            id: scope

            required property ShellScreen modelData

            readonly property ScreenState screenState: ShellState.forScreen(modelData)

            LazyLoader {
                id: loader

                active: scope.screenState?.quicknote ?? false

                onActiveChanged: {
                    if (!active)
                        CUtils.trimMemory();
                }

                StyledWindow {
                    id: win

                    screen: scope.modelData

                    name: "quicknote"

                    WlrLayershell.exclusionMode: ExclusionMode.Ignore

                    WlrLayershell.layer: WlrLayer.Overlay

                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

                    anchors.top: true

                    anchors.bottom: true

                    anchors.right: true

                    anchors.left: true

                    Item {
                        id: contentHost

                        property var content: null
                        property var contentComponent: null

                        function loadContent(): void {
                            if (content)
                                return;
                            if (!contentComponent)
                                contentComponent = Qt.createComponent("QuickNoteContent.qml");
                            if (contentComponent.status !== Component.Ready) {
                                console.warn("Failed to load quick note content:", contentComponent.errorString());
                                return;
                            }
                            content = contentComponent.createObject(contentHost, {
                                screen: win.screen
                            });
                            content.width = Qt.binding(() => contentHost.width);
                            content.height = Qt.binding(() => contentHost.height);
                        }

                        anchors.fill: parent

                        Component.onCompleted: loadContent()

                        Connections {
                            function onCloseRequested() {
                                scope.screenState.quicknote = false;
                            }

                            target: contentHost.content
                        }
                    }
                }
            }
        }
    }

    IpcHandler {
        function open(): void {
            const s = ShellState.forActive();
            if (s) {
                QuickNoteState.captureContext();
                s.quicknote = true;
            }
        }

        function close(): void {
            const s = ShellState.forActive();
            if (s)
                s.quicknote = false;
        }

        function toggle(): void {
            const s = ShellState.forActive();
            if (s) {
                if (!s.quicknote)
                    QuickNoteState.captureContext();
                s.quicknote = !s.quicknote;
            }
        }

        target: "quicknote"
    }
}
