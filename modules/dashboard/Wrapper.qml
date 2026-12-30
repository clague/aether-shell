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

    function openFacePicker(): void {
        ensureFacePicker();
        if (root.facePicker)
            root.facePicker.open();
    }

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

    onShouldBeActiveChanged: {
        if (shouldBeActive)
            content.load();
    }

    onVisibleChanged: {
        if (!visible && Config.dashboard.enabled)
            content.releaseSecondary();
    }

    visible: offsetScale < 1
    anchors.topMargin: (-implicitHeight - 5) * offsetScale
    implicitHeight: content.implicitHeight
    implicitWidth: content.implicitWidth || 854 // Hard coded fallback for first open
    opacity: 1 - offsetScale

    // Slide this panel as one rasterised texture instead of re-rasterising its text every
    // frame; see T67.
    layer.enabled: visible

    layer.smooth: true
    layer.effect: BicubicLayer {}

    Behavior on offsetScale {
        Anim {}
    }

    // Pre-warm Content.qml (current tab only) so opening Dashboard is instant with
    // exact layout geometry; secondary tabs load asynchronously only while open.
    Timer {
        id: prewarmTimer

        interval: 1000
        running: Config.dashboard.enabled
        onTriggered: content.load()
    }

    Item {
        id: content

        property var item: null
        property var component: null
        property ScreenState screenState: root.screenState
        property bool dashboardEnabled: Config.dashboard.enabled

        function ensureComponent(): void {
            if (!component && dashboardEnabled)
                component = Qt.createComponent("Content.qml");
        }

        function load(): void {
            if (item || !dashboardEnabled)
                return;
            ensureComponent();
            if (!component || component.status !== Component.Ready) {
                if (component)
                    console.warn("Failed to load dashboard content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                screenState: content.screenState,
                openFacePicker: () => root.openFacePicker(),
                panelVisible: root.visible,
                panelOpen: root.shouldBeActive
            });
            item.panelVisible = Qt.binding(() => root.visible);
            item.panelOpen = Qt.binding(() => root.shouldBeActive);
        }

        function releaseSecondary(): void {
            if (root.facePicker && !root.facePicker.active) {
                root.facePicker.destroy();
                root.facePicker = null;
                root.facePickerComponent = null;
            }
            CUtils.trimMemory();
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
            component = null;
            releaseSecondary();
        }

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        implicitWidth: item ? item.implicitWidth : 0
        implicitHeight: item ? item.implicitHeight : 0

        onDashboardEnabledChanged: {
            if (!dashboardEnabled)
                unload();
            else if (root.shouldBeActive)
                load();
        }

        Component.onCompleted: {
            if (root.shouldBeActive)
                load();
        }
    }
}
