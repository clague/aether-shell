pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen

    readonly property ScreenState screenState: ShellState.forScreen(screen)
    property real offsetScale: screenState.workspaceDrawer ? 0 : 1

    property real slideAmount: (-implicitWidth - Config.border.thickness - Tokens.spacing.medium) * offsetScale

    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.leftMargin: slideAmount
    anchors.rightMargin: slideAmount

    implicitWidth: 200
    visible: offsetScale < 0.999
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    // The panel itself always exists: modules/drawers aliases it (Panels.qml), reads its
    // offsetScale for a region (Regions.qml) and feeds a deform matrix from it
    // (ContentWindow.qml). Making the root conditional would leave all three on a null,
    // which is the alias graph T1 exists to warn about.
    //
    // Its *content* is another matter, and that is where the cost is -- a Repeater tracking
    // every toplevel. With OP's overview selected this panel is never opened, so the content
    // has no reason to be built.
    Item {
        id: contentLoader

        property bool active: GlobalConfig.aether.variants.overview === AetherVariant.Midnight && (root.screenState.workspaceDrawer || root.offsetScale < 0.999)
        property var item: null
        property var component: null

        function load(): void {
            if (item)
                return;
            if (!component)
                component = Qt.createComponent("WorkspaceOverviewContent.qml");
            if (component.status !== Component.Ready) {
                console.warn("Failed to load workspace overview content:", component.errorString());
                return;
            }
            item = component.createObject(contentLoader, {
                screen: root.screen
            });
            item.screen = Qt.binding(() => root.screen);
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
        }

        anchors.fill: parent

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
        interval: 1000
        running: GlobalConfig.aether.features.overview && GlobalConfig.aether.variants.overview === AetherVariant.Midnight
        onTriggered: contentLoader.load()
    }
}
