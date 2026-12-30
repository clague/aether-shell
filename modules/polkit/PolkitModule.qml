pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Polkit 0.1
import Aether
import qs.services

Scope {
    id: root

    property var polkitDialog: null
    property var askpassDialog: null

    function ensurePolkitDialog(): void {
        if (root.polkitDialog)
            return;
        const component = Qt.createComponent("../../components/PolkitDialog.qml");
        if (component.status !== Component.Ready) {
            console.warn("Failed to load polkit dialog:", component.errorString());
            return;
        }
        root.polkitDialog = component.createObject(root, {
            agent: agent,
            screen: Quickshell.screens[0]
        });
    }

    function ensureAskpassDialog(): void {
        if (root.askpassDialog)
            return;
        const component = Qt.createComponent("AskpassDialog.qml");
        if (component.status !== Component.Ready) {
            console.warn("Failed to load askpass dialog:", component.errorString());
            return;
        }
        root.askpassDialog = component.createObject(root, {
            askpass: Askpass,
            screen: Quickshell.screens[0]
        });
    }

    Component.onCompleted: {
        if (agent.isActive)
            ensurePolkitDialog();
        if (Askpass.active)
            ensureAskpassDialog();
    }

    PolkitAgent {
        id: agent
        // PolkitAgent handles dbus registration automatically.
    }

    Connections {
        function onIsActiveChanged() {
            if (agent.isActive) {
                root.ensurePolkitDialog();
            } else if (root.polkitDialog) {
                root.polkitDialog.destroy();
                root.polkitDialog = null;
                CUtils.trimMemory();
            }
        }

        target: agent
    }

    // The same prompt for programs with no terminal of their own, driven by scripts/askpass.sh
    // (SSH_ASKPASS / SUDO_ASKPASS). It shares the module because both answer the same question.
    Connections {
        function onActiveChanged() {
            if (Askpass.active) {
                root.ensureAskpassDialog();
            } else if (root.askpassDialog) {
                root.askpassDialog.destroy();
                root.askpassDialog = null;
                CUtils.trimMemory();
            }
        }

        target: Askpass
    }

    IpcHandler {
        function isRegistered(): bool {
            return agent.isRegistered;
        }

        function isActive(): bool {
            return agent.isActive;
        }

        target: "polkit"
    }
}
