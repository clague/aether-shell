pragma ComponentBehavior: Bound

import QtQuick
import Aether
import Aether.Config
import qs.components
import qs.components.effects

Item {
    id: root

    required property ScreenState screenState
    property var popouts
    property var utilities
    readonly property Props props: Props {}

    readonly property bool shouldBeActive: screenState.sidebar && Config.sidebar.enabled
    property real offsetScale: shouldBeActive ? 0 : 1

    property real slideAmount: (-implicitWidth - Config.border.thickness - Tokens.spacing.medium) * offsetScale

    property bool isStreaming: false

    visible: offsetScale < 0.999
    anchors.leftMargin: slideAmount
    anchors.rightMargin: slideAmount
    implicitWidth: Tokens.sizes.sidebar.width
    opacity: 1 - offsetScale

    // Slide this panel as one rasterised texture instead of re-rasterising its text every
    // frame; see T67.
    layer.enabled: visible
    layer.smooth: true
    layer.effect: BicubicLayer {}

    Behavior on offsetScale {
        Anim {}
    }

    Item {
        id: content

        property var item: null
        property var component: null
        property Props props: root.props
        property ScreenState screenState: root.screenState
        property var popouts: root.popouts
        property var utilities: root.utilities
        property bool active: root.shouldBeActive || root.visible || root.isStreaming

        function ensureComponent(): void {
            if (!component)
                component = Qt.createComponent("Content.qml");
        }

        function load(): void {
            if (item)
                return;
            ensureComponent();
            if (component.status !== Component.Ready) {
                console.warn("Failed to load sidebar content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                props: content.props,
                screenState: content.screenState,
                popouts: content.popouts,
                utilities: content.utilities
            });
            item.anchors.fill = content;
            item.implicitWidth = Qt.binding(() => Tokens.sizes.sidebar.width - content.anchors.leftMargin - content.anchors.margins);
            item.sidebarStreamingChanged.connect(() => {
                root.isStreaming = item.sidebarStreaming;
            });
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
            component = null;
            CUtils.trimMemory();
        }

        anchors.top: parent.top
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        anchors.leftMargin: Tokens.padding.large
        anchors.margins: CUtils.clamp(anchors.leftMargin - Config.border.thickness, 0, anchors.leftMargin)
        anchors.bottomMargin: 0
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
