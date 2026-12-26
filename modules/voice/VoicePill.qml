pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.components.containers
import qs.services

Scope {
    id: root

    Variants {
        model: Screens.screens

        Scope {
            id: scope

            required property ShellScreen modelData

            LazyLoader {
                active: VoiceTyping.active

                StyledWindow {
                    id: win

                    screen: scope.modelData

                    name: "voicepill"
                    WlrLayershell.exclusionMode: ExclusionMode.Ignore
                    WlrLayershell.layer: WlrLayer.Overlay
                    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

                    anchors.top: true
                    anchors.bottom: true
                    anchors.left: true
                    anchors.right: true
                    color: "transparent"

                    mask: Region {
                        x: Math.max(0, content.x - 8)
                        y: Math.max(0, content.y - 8)
                        width: content.width + 16
                        height: content.height + 16
                    }

                    VoicePillContent {
                        id: content

                        parentWidth: win.width
                        parentHeight: win.height
                    }
                }
            }
        }
    }
}
