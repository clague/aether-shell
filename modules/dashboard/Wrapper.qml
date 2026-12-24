pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.effects
import qs.utils

Item {
    id: root

    required property ScreenState screenState
    property var facePicker: null
    property var facePickerComponent: null

    readonly property real nonAnimHeight: content.item?.nonAnimHeight ?? 0
    readonly property bool shouldBeActive: screenState.dashboard && Config.dashboard.enabled
    property real offsetScale: shouldBeActive ? 0 : 1

    function applyProfilePicture(path: string): void {
        if (CUtils.copyFile(Qt.resolvedUrl(path), Qt.resolvedUrl(`${Paths.home}/.face`)))
            // TRANSLATORS: %1 = a file path
            Quickshell.execDetached(["notify-send", "-a", "aether-shell", "-u", "low", "-h", `STRING:image-path:${path}`, Tr.tr("Profile picture changed"), Tr.tr("Profile picture changed to %1").arg(Paths.shortenHome(path))]);
        else
            // TRANSLATORS: %1 = a file path
            Quickshell.execDetached(["notify-send", "-a", "aether-shell", "-u", "critical", Tr.tr("Unable to change profile picture"), Tr.tr("Failed to change profile picture to %1").arg(Paths.shortenHome(path))]);
    }

    function ensureFacePicker(): void {
        if (root.facePicker)
            return;
        if (!root.facePickerComponent)
            root.facePickerComponent = Qt.createComponent("../../components/filedialog/FileDialog.qml");
        if (root.facePickerComponent.status !== Component.Ready) {
            console.warn("Failed to load profile picture picker:", root.facePickerComponent.errorString());
            return;
        }
        root.facePicker = root.facePickerComponent.createObject(root, {
            title: Tr.tr("Select a profile picture"),
            filterLabel: Tr.tr("Image files"),
            filters: Images.validImageExtensions
        });
        root.facePicker.accepted.connect(function (path) {
            root.applyProfilePicture(path);
        });
    }

    visible: offsetScale < 1
    anchors.topMargin: (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 854 // Hard coded fallback for first open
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
        property bool active: root.shouldBeActive || root.visible

        function load(): void {
            if (item)
                return;
            root.ensureFacePicker();
            if (!root.facePicker)
                return;
            if (!component)
                component = Qt.createComponent("Content.qml");
            if (component.status !== Component.Ready) {
                console.warn("Failed to load dashboard content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                screenState: content.screenState,
                facePicker: root.facePicker
            });
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
        }

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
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
        interval: 400
        running: Config.dashboard.enabled
        onTriggered: content.load()
    }
}
