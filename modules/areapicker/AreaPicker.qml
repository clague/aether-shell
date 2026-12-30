pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Aether
import qs.components.containers
import qs.components.misc
import qs.services

Scope {
    LazyLoader {
        id: root

        property bool freeze
        property bool closing
        property bool clipboardOnly
        property bool searchMode

        onActiveChanged: {
            if (!active)
                CUtils.trimMemory();
        }

        Variants {
            model: Screens.screens

            StyledWindow {
                id: win

                required property ShellScreen modelData

                screen: modelData
                name: "area-picker"
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: WlrLayer.Overlay
                WlrLayershell.keyboardFocus: root.closing ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
                mask: root.closing ? empty : null

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                Region {
                    id: empty
                }

                Item {
                    id: pickerHost

                    property var picker: null
                    property var pickerComponent: null

                    function loadPicker(): void {
                        if (picker)
                            return;
                        if (!pickerComponent)
                            pickerComponent = Qt.createComponent("Picker.qml");
                        if (pickerComponent.status !== Component.Ready) {
                            console.warn("Failed to load screenshot picker:", pickerComponent.errorString());
                            return;
                        }
                        picker = pickerComponent.createObject(pickerHost, {
                            loader: root,
                            screen: win.modelData
                        });
                        picker.width = Qt.binding(() => pickerHost.width);
                        picker.height = Qt.binding(() => pickerHost.height);
                    }

                    anchors.fill: parent

                    Component.onCompleted: loadPicker()
                }
            }
        }
    }

    IpcHandler {
        function open(): void {
            root.freeze = false;
            root.closing = false;
            root.clipboardOnly = false;
            root.searchMode = false;
            root.activeAsync = true;
        }

        function openFreeze(): void {
            root.freeze = true;
            root.closing = false;
            root.clipboardOnly = false;
            root.searchMode = false;
            root.activeAsync = true;
        }

        function openClip(): void {
            root.freeze = false;
            root.closing = false;
            root.clipboardOnly = true;
            root.searchMode = false;
            root.activeAsync = true;
        }

        function openFreezeClip(): void {
            root.freeze = true;
            root.closing = false;
            root.clipboardOnly = true;
            root.searchMode = false;
            root.activeAsync = true;
        }

        function openSearch(): void {
            root.searchMode = true;
            root.freeze = false;
            root.closing = false;
            root.clipboardOnly = false;
            root.activeAsync = true;
        }

        function openWindow(): void {
            // Kept as an alias: the normal picker already distinguishes a window click from a
            // dragged region.
            root.freeze = false;
            root.closing = false;
            root.clipboardOnly = false;
            root.searchMode = false;
            root.activeAsync = true;
        }

        target: "picker"
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshot"
        description: "Click a window for its surface, or drag a region"
        onPressed: {
            root.freeze = false;
            root.closing = false;
            root.clipboardOnly = false;
            root.searchMode = false;
            root.activeAsync = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshotFreeze"
        description: "Click a window or drag a region on a frozen frame"
        onPressed: {
            root.freeze = true;
            root.closing = false;
            root.clipboardOnly = false;
            root.searchMode = false;
            root.activeAsync = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshotClip"
        description: "Click a window or drag a region; copy only"
        onPressed: {
            root.freeze = false;
            root.closing = false;
            root.clipboardOnly = true;
            root.searchMode = false;
            root.activeAsync = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshotFreezeClip"
        description: "Click a window or drag a region on a frozen frame; copy only"
        onPressed: {
            root.freeze = true;
            root.closing = false;
            root.clipboardOnly = true;
            root.searchMode = false;
            root.activeAsync = true;
        }
    }

    // qmllint disable unresolved-type
    CustomShortcut {
        // qmllint enable unresolved-type
        name: "screenshotWindow"
        description: "Alias for the screenshot picker (click window or drag region)"
        onPressed: {
            root.freeze = false;
            root.closing = false;
            root.clipboardOnly = false;
            root.searchMode = false;
            root.activeAsync = true;
        }
    }
}
