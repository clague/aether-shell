pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import Aether.Config
import Aether.Services
import Aether.State
import qs.components
import qs.components.containers
import qs.services

Variants {
    model: Screens.screens.filter(s => GlobalConfig.forScreen(s.name).background.enabled)

    StyledWindow {
        id: win

        required property ShellScreen modelData

        // Don't keep two fullscreen surfaces mapped per screen when overlay
        // lyrics are off or disabled — same condition as the content loader
        readonly property bool lyricsActive: Config.background.desktopLyrics.enabled && Config.background.desktopLyrics.overlay && !(RuntimeState.gameMode && GlobalConfig.utilities.gameMode.disableDesktopLyrics)

        // Same reasoning as BadAppleOverlay in reverse: with no lyrics there is nothing to
        // draw, and an unmapped layer surface releases its buffers. Most tracks have no
        // synced lyrics, so this is the common case rather than the exception.
        readonly property bool lyricsVisible: lyricsActive && Lyrics.hasLyrics

        visible: lyricsVisible

        screen: modelData
        name: "desktopLyricsOverlay"
        WlrLayershell.exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {}
        color: "transparent"
        surfaceFormat.opaque: false

        anchors.top: true
        anchors.bottom: true
        anchors.left: true
        anchors.right: true

        Item {
            id: lyricsLoader

            readonly property int lyricsBarZone: Visibilities.bars.get(win.modelData.name)?.exclusiveZone ?? (Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness))
            readonly property int lyricsBaseMargin: Tokens.padding.large * 2

            property bool active: win.lyricsVisible
            property var item: null
            property var component: null

            function load(): void {
                if (item || !active)
                    return;
                if (!component)
                    component = Qt.createComponent("DesktopLyrics.qml");
                if (component.status !== Component.Ready) {
                    console.warn("Failed to load desktop lyrics overlay:", component.errorString());
                    return;
                }
                item = component.createObject(lyricsLoader, {
                    screen: win.modelData,
                    wallpaper: null,
                    absX: lyricsLoader.x,
                    absY: lyricsLoader.y
                });
                if (!item)
                    return;
                item.absX = Qt.binding(() => lyricsLoader.x);
                item.absY = Qt.binding(() => lyricsLoader.y);
            }

            function unload(): void {
                if (!item)
                    return;
                item.destroy();
                item = null;
            }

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

            anchors.margins: lyricsBaseMargin
            anchors.leftMargin: Config.bar.position === "left" ? lyricsBaseMargin + lyricsBarZone : lyricsBaseMargin
            anchors.rightMargin: Config.bar.position === "right" ? lyricsBaseMargin + lyricsBarZone : lyricsBaseMargin
            anchors.topMargin: Config.bar.position === "top" ? lyricsBaseMargin + lyricsBarZone : lyricsBaseMargin
            anchors.bottomMargin: Config.bar.position === "bottom" ? lyricsBaseMargin + lyricsBarZone : lyricsBaseMargin

            anchors.horizontalCenterOffset: {
                if (Config.bar.position === "left")
                    return lyricsBarZone / 2;
                if (Config.bar.position === "right")
                    return -lyricsBarZone / 2;
                return 0;
            }
            anchors.verticalCenterOffset: {
                if (Config.bar.position === "top")
                    return lyricsBarZone / 2;
                if (Config.bar.position === "bottom")
                    return -lyricsBarZone / 2;
                return 0;
            }

            state: Config.background.desktopLyrics.position
            states: [
                State {
                    name: "top-left"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.top: parent.top
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "top-center"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.top: parent.top
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "top-right"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.top: parent.top
                        anchors.right: parent.right
                    }
                },
                State {
                    name: "middle-left"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "middle-center"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "middle-right"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.right: parent.right
                    }
                },
                State {
                    name: "bottom-left"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left
                    }
                },
                State {
                    name: "bottom-center"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.bottom: parent.bottom
                        anchors.horizontalCenter: parent.horizontalCenter
                    }
                },
                State {
                    name: "bottom-right"

                    AnchorChanges {
                        target: lyricsLoader
                        anchors.bottom: parent.bottom
                        anchors.right: parent.right
                    }
                }
            ]

            transitions: Transition {
                AnchorAnim {}
            }
        }
    }
}
