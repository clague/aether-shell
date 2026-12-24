pragma ComponentBehavior: Bound

import "./components"
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Aether.Config
import qs.components
import qs.services
import qs.modules.overview

Item {
    id: root

    required property ShellScreen screen

    readonly property HyprlandMonitor monitor: Hypr.monitorFor(screen)

    signal closeRequested

    function activeCarousel(): var {
        if (OverviewState.activeTab === 0)
            return workspacesLoader.item;
        if (OverviewState.activeTab === 1)
            return specialsLoader.item;
        return null;
    }

    function moveSelection(dx: int, dy: int): void {
        const carousel = root.activeCarousel();
        if (carousel)
            carousel.moveSelection(dx, dy); // qmllint disable missing-property
    }

    function activateSelection(): void {
        if (OverviewState.activeTab === 0) {
            const workspaces = OverviewState.getNormalWorkspaces(root.monitor);
            if (workspaces.length === 0)
                return;
            const idx = Math.max(0, Math.min(workspaces.length - 1, OverviewState.selectedCardIndex));
            OverviewState.focusWorkspace(workspaces[idx].id, () => root.closeRequested());
        } else if (OverviewState.activeTab === 1) {
            const specialWorkspaces = OverviewState.getSpecialWorkspaces();
            if (specialWorkspaces.length === 0)
                return;
            const idx = Math.max(0, Math.min(specialWorkspaces.length - 1, OverviewState.selectedSpecialIndex));
            OverviewState.toggleSpecialWorkspace(specialWorkspaces[idx].name, () => root.closeRequested());
        }
    }

    focus: true

    Component.onDestruction: OverviewState.reset()

    Keys.onEscapePressed: event => {
        event.accepted = true;
        root.closeRequested();
    }

    Keys.onReturnPressed: event => {
        event.accepted = true;
        root.activateSelection();
    }

    Keys.onEnterPressed: event => {
        event.accepted = true;
        root.activateSelection();
    }

    Keys.onLeftPressed: event => {
        event.accepted = true;
        root.moveSelection(-1, 0);
    }

    Keys.onRightPressed: event => {
        event.accepted = true;
        root.moveSelection(1, 0);
    }

    Keys.onUpPressed: event => {
        event.accepted = true;
        root.moveSelection(0, -1);
    }

    Keys.onDownPressed: event => {
        event.accepted = true;
        root.moveSelection(0, 1);
    }

    WheelHandler {
        id: wheelHandler

        property real accumulated: 0
        property int lastTab: OverviewState.activeTab

        enabled: OverviewState.activeTab === 0 || OverviewState.activeTab === 1
        acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad

        onEnabledChanged: accumulated = 0
        onLastTabChanged: accumulated = 0

        onWheel: event => {
            const delta = Math.abs(event.angleDelta.x) > Math.abs(event.angleDelta.y) ? event.angleDelta.x : event.angleDelta.y;
            if (delta === 0)
                return;
            accumulated += delta;
            const steps = Math.trunc(accumulated / 120);
            if (steps === 0)
                return;
            accumulated -= steps * 120;
            const carousel = root.activeCarousel();
            if (carousel && carousel.stepSelection(steps)) // qmllint disable missing-property
                event.accepted = true;
        }
    }

    // Blurred Glassmorphic Backdrop
    StyledRect {
        id: bg

        anchors.fill: parent
        color: Colours.tPalette.m3surface
        opacity: Colours.transparency.enabled ? 0.55 : 0.75

        TapHandler {
            onTapped: root.focus = true
        }
    }

    Item {
        anchors.fill: parent

        // 1. Top Header (Search & Tabs)
        Header {
            id: header

            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            onCloseRequested: root.closeRequested()
        }

        // 2. Bottom Footer (Keys & Gestures)
        NavigationFooter {
            id: footer

            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: Tokens.padding.medium
        }

        // 3. Middle Content Area (Switched by active tab)
        Item {
            anchors.top: header.bottom
            anchors.bottom: footer.top
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.topMargin: Tokens.padding.small
            anchors.bottomMargin: Tokens.padding.small
            clip: false

            // Build only the active tab when the overview opens, instead of instantiating
            // every tab's live screencopy previews up front.
            Loader {
                id: workspacesLoader

                anchors.fill: parent
                active: OverviewState.activeTab === 0
                sourceComponent: Component {
                    WorkspaceCarousel {
                        anchors.fill: parent
                        monitor: root.monitor
                        onCloseRequested: root.closeRequested()
                    }
                }
            }

            Loader {
                id: specialsLoader

                anchors.fill: parent
                active: OverviewState.activeTab === 1
                sourceComponent: Component {
                    SpecialCarousel {
                        anchors.fill: parent
                        monitor: root.monitor
                        onCloseRequested: root.closeRequested()
                    }
                }
            }

            Loader {
                anchors.fill: parent
                active: OverviewState.activeTab === 2
                sourceComponent: Component {
                    AllWindowsGrid {
                        anchors.fill: parent
                        monitor: root.monitor
                        onCloseRequested: root.closeRequested()
                    }
                }
            }
        }
    }
}
