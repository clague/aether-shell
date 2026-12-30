pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Wayland
import Aether
import qs.components
import qs.components.containers
import qs.services
import qs.modules.overview

Scope {
    id: root

    Variants {
        model: Screens.screens

        Scope {
            id: scope

            required property ShellScreen modelData
            readonly property ScreenState screenState: ShellState.forScreen(modelData)
            property bool overviewOpen: false

            function syncOverview(): void {
                const wanted = scope.screenState?.overview ?? false;
                if (wanted) {
                    scope.overviewOpen = true;
                    if (loader.item && loader.item.closing) // qmllint disable missing-property
                        loader.item.openAnimated(); // qmllint disable missing-property
                } else if (scope.overviewOpen) {
                    // qmllint disable missing-property
                    if (loader.item)
                        loader.item.closeAnimated();
                    else
                        scope.overviewOpen = false;
                }
            }

            Component.onCompleted: scope.syncOverview()
            onScreenStateChanged: scope.syncOverview()

            Connections {
                function onOverviewChanged(): void {
                    scope.syncOverview();
                }

                target: scope.screenState
            }

            LazyLoader {
                id: loader

                active: scope.overviewOpen

                StyledWindow {
                    id: win

                    readonly property bool closing: content.closing

                    function openAnimated(): void {
                        content.openAnimated();
                    }

                    function closeAnimated(): void {
                        content.closeAnimated();
                    }

                    screen: scope.modelData
                    name: "overview"
                    WlrLayershell.exclusionMode: ExclusionMode.Ignore
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: content.closing ? WlrKeyboardFocus.None : WlrKeyboardFocus.OnDemand
                    mask: content.closing ? empty : null

                    anchors.top: true
                    anchors.bottom: true
                    anchors.right: true
                    anchors.left: true

                    Region {
                        id: empty
                    }

                    HyprlandFocusGrab {
                        active: !content.closing
                        windows: [win]
                    }

                    OverviewContent {
                        id: content

                        anchors.fill: parent
                        screen: win.screen

                        onCloseRequested: {
                            if (scope.screenState && scope.screenState.overview)
                                scope.screenState.overview = false;
                            else
                                scope.syncOverview();
                        }
                        onClosed: {
                            scope.overviewOpen = false;
                            CUtils.trimMemory();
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
                OverviewState.reset();
                s.overview = true;
            }
        }

        function close(): void {
            const s = ShellState.forActive();
            if (s)
                s.overview = false;
        }

        function toggle(): void {
            const s = ShellState.forActive();
            if (s) {
                if (!s.overview)
                    OverviewState.reset();
                s.overview = !s.overview;
            }
        }

        function tab(tabIndex: int): void {
            OverviewState.activeTab = tabIndex;
        }

        target: "overview"
    }
}
