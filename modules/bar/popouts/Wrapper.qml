pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import Aether
import Aether.Config
import qs.components

Item {
    id: root

    required property ShellScreen screen
    required property real offsetScale
    required property ScreenState screenState

    readonly property alias content: content
    readonly property alias winfo: winfo
    readonly property alias nexus: nexus

    readonly property real nonAnimWidth: content.shouldBeActive ? content.implicitWidth : winfo.shouldBeActive ? winfo.implicitWidth : nexus.shouldBeActive ? nexus.implicitWidth : content.implicitWidth
    readonly property real nonAnimHeight: content.shouldBeActive ? content.implicitHeight : winfo.shouldBeActive ? winfo.implicitHeight : nexus.shouldBeActive ? nexus.implicitHeight : content.implicitHeight
    readonly property Item current: content.item?.current ?? null
    readonly property bool isDetached: detachedMode.length > 0
    readonly property bool sidebarOpen: popoutState.sidebarOpen
    readonly property bool isDockPopout: currentName === "dockhover" || currentName === "dockcontext" || currentName === "activewindow" || currentName === "github"

    property alias currentName: popoutState.currentName
    property alias hasCurrent: popoutState.hasCurrent
    property alias currentSection: popoutState.currentSection
    property alias dockModel: popoutState.dockModel
    property real currentCenter

    property string detachedMode
    property string queuedMode

    // Dummy object so Tokens attached prop resolves to global config
    // Anim configs are not per-monitor
    readonly property QtObject dummy: QtObject {}

    property int animLength: dummy.Tokens.anim.durations.expressiveDefaultSpatial
    property var animCurve: dummy.Tokens.anim.expressiveDefaultSpatial // The easingCurve type is Qt 6.11+ so we gotta use var for now

    function setAnims(detach: bool): void {
        const type = `expressive${detach ? "Slow" : "Default"}Spatial`;
        animLength = dummy.Tokens.anim.durations[type];
        animCurve = dummy.Tokens.anim[type];
    }

    function detach(mode: string): void {
        setAnims(true);
        if (mode === "winfo") {
            detachedMode = mode;
        } else {
            queuedMode = mode;
            detachedMode = "any";
        }
        setAnims(false);
        focus = true;
    }

    function close(): void {
        hasCurrent = false;
        detachedMode = "";
    }

    implicitWidth: nonAnimWidth
    implicitHeight: nonAnimHeight

    focus: hasCurrent

    Keys.onEscapePressed: {
        // Forward escape to password popout if active, otherwise close
        if (currentName === "wirelesspassword" && content.item) {
            const passwordPopout = content.item?.children.find(c => c.name === "wirelesspassword");
            if (passwordPopout && passwordPopout.item) {
                passwordPopout.item.closeDialog();
                return;
            }
        }
        close();
    }

    Keys.onPressed: event => {
        // Don't intercept keys when password popout is active - let it handle them
        if (currentName === "wirelesspassword") {
            event.accepted = false;
        }
    }

    PopoutState {
        id: popoutState
        Config.screen: root.screen.name

        sidebarOpen: root.screenState.sidebar
        isHorizontal: root.Config.bar.position === "top" || root.Config.bar.position === "bottom"

        onDetachRequested: mode => root.detach(mode)
    }

    Connections {
        function onHasCurrentChanged() {
            if (!popoutState.hasCurrent)
                root.currentSection = "";
        }

        target: popoutState
    }

    HyprlandFocusGrab {
        active: root.isDetached
        windows: [QsWindow.window]
        onCleared: root.close()
    }

    Binding {
        when: root.isDetached || (root.hasCurrent && root.currentName === "wirelesspassword")

        target: QsWindow.window
        property: "WlrLayershell.keyboardFocus"
        value: WlrKeyboardFocus.OnDemand
    }

    Item {
        id: content

        property bool shouldBeActive: root.hasCurrent && !root.detachedMode
        property var item: null
        property var component: null

        function ensureComponent(): void {
            if (!component)
                component = Qt.createComponent("Content.qml");
        }

        function ensureLoaded(): void {
            if (item)
                return;
            ensureComponent();
            if (component.status !== Component.Ready) {
                console.warn("Failed to load bar popout content:", component.errorString());
                return;
            }
            item = component.createObject(content, {
                popouts: popoutState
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

        anchors.fill: parent
        implicitWidth: item ? item.implicitWidth : 0
        implicitHeight: item ? item.implicitHeight : 0
        visible: opacity > 0
        opacity: shouldBeActive ? 1 : 0

        onShouldBeActiveChanged: {
            if (shouldBeActive)
                ensureLoaded();
            else if (opacity === 0)
                unload();
        }

        onOpacityChanged: {
            if (opacity === 0 && !shouldBeActive)
                unload();
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Item {
        id: winfo

        property bool shouldBeActive: root.detachedMode === "winfo"
        property var item: null
        property var component: null

        function ensureLoaded(): void {
            if (item)
                return;
            if (!component)
                component = Qt.createComponent("../../windowinfo/WindowInfo.qml");
            if (component.status !== Component.Ready) {
                console.warn("Failed to load window info:", component.errorString());
                return;
            }
            item = component.createObject(winfo, {
                screen: root.screen,
                clientAddress: popoutState.selectedClientAddress
            });
            item.screen = Qt.binding(() => root.screen);
            item.clientAddress = Qt.binding(() => popoutState.selectedClientAddress);
        }

        function unload(): void {
            if (!item)
                return;
            item.destroy();
            item = null;
            component = null;
            CUtils.trimMemory();
        }

        anchors.centerIn: parent
        implicitWidth: item ? item.implicitWidth : 0
        implicitHeight: item ? item.implicitHeight : 0
        visible: opacity > 0
        opacity: shouldBeActive ? 1 : 0

        onShouldBeActiveChanged: {
            if (shouldBeActive) {
                ensureLoaded();
            } else {
                if (opacity === 0)
                    unload();
                popoutState.selectedClientAddress = "";
            }
        }

        onOpacityChanged: {
            if (opacity === 0 && !shouldBeActive)
                unload();
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Item {
        id: nexus

        property bool shouldBeActive: root.detachedMode === "any"
        property var popout: null
        property var popoutComponent: null

        function ensureLoaded(): void {
            if (popout)
                return;
            if (!popoutComponent)
                popoutComponent = Qt.createComponent("NexusPopout.qml");
            if (popoutComponent.status === Component.Ready)
                popout = popoutComponent.createObject(nexus, {
                    wrapper: root
                });
            else
                console.warn("Failed to load NexusPopout.qml:", popoutComponent.errorString());
        }

        function unload(): void {
            if (!popout)
                return;
            popout.destroy();
            popout = null;
            popoutComponent = null;
            CUtils.trimMemory();
        }

        anchors.centerIn: parent
        implicitWidth: popout ? popout.implicitWidth : 0
        implicitHeight: popout ? popout.implicitHeight : 0
        visible: opacity > 0
        opacity: shouldBeActive ? 1 : 0

        onShouldBeActiveChanged: {
            if (shouldBeActive)
                ensureLoaded();
            else if (opacity === 0)
                unload();
        }

        onOpacityChanged: {
            if (opacity === 0 && !shouldBeActive)
                unload();
        }

        Behavior on opacity {
            Anim {
                type: Anim.DefaultEffects
            }
        }
    }

    Behavior on implicitWidth {
        Anim {
            duration: root.animLength
            easing: root.animCurve
        }
    }

    Behavior on implicitHeight {
        enabled: root.offsetScale < 1

        Anim {
            duration: root.animLength
            easing: root.animCurve
        }
    }
}
