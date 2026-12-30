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

    readonly property string helper: `${Quickshell.shellDir}/modules/clipboard/clipboard-helper.py`

    property var cachedItems: []
    property real cardOpacity: 0

    function targetScreenState(): ScreenState {
        const active = ShellState.forActive();
        if (active)
            return active;
        if (Screens.screens.length > 0)
            return ShellState.forScreen(Screens.screens[0]);
        return null;
    }

    function toggleTab(tab: string): void {
        const state = root.targetScreenState();
        if (!state)
            return;
        if (state.clipboard && Visibilities.initialClipboardTab === tab) {
            state.clipboard = false;
        } else {
            Visibilities.initialClipboardTab = tab;
            state.clipboard = true;
        }
    }

    function openTab(tab: string): void {
        const state = root.targetScreenState();
        if (!state)
            return;
        Visibilities.initialClipboardTab = tab;
        state.clipboard = true;
    }

    function close(): void {
        let closedAny = false;
        for (const screen of Screens.screens) {
            const state = ShellState.forScreen(screen);
            if (state?.clipboard) {
                state.clipboard = false;
                closedAny = true;
            }
        }
        if (closedAny) {
            root.cachedItems = [];
            CUtils.trimMemory();
        }
    }

    Variants {
        model: Screens.screens

        Scope {
            id: scope

            required property ShellScreen modelData
            readonly property ScreenState screenState: ShellState.forScreen(modelData)

            LazyLoader {
                id: loader

                active: scope.screenState?.clipboard ?? false

                StyledWindow {
                    id: win

                    screen: scope.modelData

                    name: "clipboard"
                    WlrLayershell.exclusionMode: ExclusionMode.Ignore
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

                    anchors.top: true
                    anchors.bottom: true
                    anchors.right: true
                    anchors.left: true

                    MouseArea {
                        anchors.fill: parent

                        onClicked: content.requestClose()

                        Rectangle {
                            anchors.fill: parent
                            color: Qt.rgba(0, 0, 0, 0.25)
                            opacity: root.cardOpacity
                        }
                    }

                    ClipboardContent {
                        id: content

                        anchors.fill: parent
                        initialTab: Visibilities.initialClipboardTab
                        initialItems: root.cachedItems

                        onItemsUpdated: items => {
                            root.cachedItems = items;
                        }
                        onCloseRequested: {
                            if (scope.screenState) {
                                scope.screenState.clipboard = false;
                                root.cachedItems = [];
                                CUtils.trimMemory();
                            }
                        }
                        onCardOpacityChanged: root.cardOpacity = content.cardOpacity
                    }
                }
            }
        }
    }

    IpcHandler {
        function open(): void {
            root.openTab("clipboard");
        }

        function openTab(tab: string): void {
            root.openTab(tab || "clipboard");
        }

        function close(): void {
            root.close();
        }

        function toggle(): void {
            root.toggleTab("clipboard");
        }

        function toggleTab(tab: string): void {
            root.toggleTab(tab || "clipboard");
        }

        target: "clipboard"
    }
}
