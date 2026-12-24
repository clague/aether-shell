import QtQuick
import Aether.Config
import qs.components
import qs.modules.nexus

ClipRect {
    id: root

    required property var wrapper

    radius: Tokens.rounding.extraLarge
    implicitWidth: nexusInner.implicitWidth
    implicitHeight: nexusInner.implicitHeight

    Nexus {
        id: nexusInner

        anchors.fill: parent
        nState.screen: root.wrapper.screen
        nState.animatingContainer: root.wrapper.nexus.opacity < 1
        // The bar can detach the popout straight onto a settings page. Look the page up
        // by its mode so reordering the Nexus sidebar does not silently open the wrong one.
        nState.currentPageIdx: {
            const i = PageRegistry.pages.findIndex(p => p.mode === root.wrapper.queuedMode); // qmllint disable missing-property
            return i >= 0 ? i : 0;
        }
        onClose: root.wrapper.close()
    }
}
