pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Aether.Config
import qs.components.containers
import qs.services
import qs.modules.background

Variants {
    model: GlobalConfig.aether.features.badApple ? Quickshell.screens : []

    StyledWindow {
        id: root

        required property ShellScreen modelData

        screen: modelData
        name: "drawers" // Use 'drawers' namespace so Hyprland blurs it automatically

        // A hidden layer surface holds no buffers. This window is full screen on every
        // display and only has something to show while the video plays, so map it only
        // then instead of leaving a 2560x1440 surface (and its swapchain) resident for
        // a feature that is idle almost all the time.
        visible: BadApplePlayer.shouldPlay
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Bottom
        color: "transparent"

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        mask: Region {
            width: root.width
            height: root.height
        }

        Item {
            id: badAppleMaskContainer

            anchors.fill: parent
            layer.enabled: BadApplePlayer.shouldPlay
            layer.effect: BadApplePlayer.shouldPlay ? badAppleShaderComponent : null

            Rectangle {
                anchors.fill: parent
                color: GlobalConfig.appearance.pitchBlack ? "#000000" : Colours.tPalette.m3surface
                visible: BadApplePlayer.shouldPlay
                opacity: 1.0
            }
        }

        Component {
            id: badAppleShaderComponent

            ShaderEffect {
                property variant mask: ShaderEffectSource {
                    sourceItem: badAppleMaskSource.item ? badAppleMaskSource.item.videoOutput : null // qmllint disable missing-property
                    hideSource: true
                }
                property real videoRatio: {
                    const out = badAppleMaskSource.item ? badAppleMaskSource.item.videoOutput : null; // qmllint disable missing-property
                    if (out && out.sourceRect.height > 0)
                        return out.sourceRect.width / out.sourceRect.height;
                    return 16.0 / 9.0;
                }
                property real screenRatio: root.width / root.height

                fragmentShader: "qrc:/shaders/badapple.frag.qsb"
            }
        }

        Loader {
            id: badAppleMaskSource

            active: BadApplePlayer.shouldPlay
            anchors.fill: parent
            opacity: 0.0
            source: active ? "BadAppleVideo.qml" : ""
            onLoaded: {
                if (item)
                    item.screenModel = root.screen; // qmllint disable missing-property
            }
        }
    }
}
