pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether
import Aether.Config
import qs.components
import qs.components.effects
import qs.modules.sidebar as Sidebar
import qs.modules.bar.popouts as BarPopouts

Item {
    id: root

    required property ScreenState screenState
    required property Sidebar.Wrapper sidebar
    required property BarPopouts.Wrapper popouts
    property real horizontalStretch
    property matrix4x4 deformMatrix

    readonly property PersistentProperties props: PersistentProperties {
        property bool recordingListExpanded: false
        property string recordingConfirmDelete
        property string recordingMode

        property bool quickShareListExpanded: false
        property bool quickShareDeviceSelectorOpen: false
        property bool quickShareFileDialogOpen: false

        property string quickShareConfirmDeletePath
        property int quickShareConfirmDeleteIndex: -1

        reloadableId: "utilities"
    }
    readonly property bool showUtils: (screenState.utilities || props.quickShareDeviceSelectorOpen || props.quickShareFileDialogOpen) && Config.utilities.enabled && !(screenState.session && Config.session.enabled) // qmllint disable missing-property
    readonly property bool shouldBeActive: sidebar.shouldBeActive || showUtils
    readonly property real totalPadding: content.anchors.margins + CUtils.clamp(content.anchors.margins - Config.border.thickness, 0, content.anchors.margins)
    readonly property real nonAnimHeight: (content.item?.nonAnimHeight ?? 0) + totalPadding
    property real offsetScale: shouldBeActive ? 0 : 1
    property real utilLerp: showUtils ? 0 : 1
    property real sidebarLerp

    visible: offsetScale < 1
    anchors.bottomMargin: Config.bar.position === "bottom" ? 0 : (-implicitHeight - 5) * offsetScale
    anchors.topMargin: Config.bar.position === "bottom" ? (-implicitHeight - 5) * offsetScale : 0
    implicitHeight: content.implicitHeight + totalPadding
    implicitWidth: {
        const a = sidebar.width * (1 - sidebar.offsetScale) * horizontalStretch;
        const b = Tokens.sizes.utilities.width;
        const t = Math.min(sidebarLerp, Math.max(0, utilLerp));
        return a * t + b * (1 - t);
    }
    opacity: 1 - offsetScale

    // Slide this panel as one rasterised texture instead of re-rasterising its text every
    // frame; see T67.
    layer.enabled: visible
    layer.smooth: true
    layer.effect: BicubicLayer {}

    states: State {
        name: "attachedToSidebar"
        when: root.sidebar.shouldBeActive

        PropertyChanges {
            root.sidebarLerp: 1
        }
    }

    transitions: [
        Transition {
            from: ""

            Anim {
                property: "sidebarLerp"
                duration: Tokens.anim.durations.expressiveDefaultSpatial / 2
                easing: Tokens.anim.standardAccel
            }
        },
        Transition {
            to: ""

            Anim {
                property: "sidebarLerp"
                duration: Tokens.anim.durations.expressiveDefaultSpatial / 2
                easing: Tokens.anim.standardDecel
            }
        }
    ]

    Behavior on offsetScale {
        Anim {}
    }

    Behavior on utilLerp {
        Anim {}
    }

    Item {
        id: content

        property var item: null
        property var component: null
        property var props: root.props
        property ScreenState screenState: root.screenState
        property BarPopouts.Wrapper popouts: root.popouts
        property matrix4x4 deformMatrix: root.deformMatrix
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
                console.warn("Failed to load utilities content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                props: content.props,
                screenState: content.screenState,
                popouts: content.popouts,
                deformMatrix: content.deformMatrix
            });
            item.implicitWidth = Qt.binding(() => root.implicitWidth - root.totalPadding);
            item.deformMatrix = Qt.binding(() => content.deformMatrix);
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
        anchors.left: parent.left
        anchors.margins: Tokens.padding.large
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
