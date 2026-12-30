pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Aether
import Aether.Config
import Aether.I18n
import Aether.State
import qs.components
import qs.components.containers
import qs.services

Variants {
    model: Screens.screens.filter(s => GlobalConfig.forScreen(s.name).background.enabled)

    Scope {
        id: bgScope

        required property ShellScreen modelData

        readonly property var screenConfig: GlobalConfig.forScreen(modelData.name)
        readonly property string wallPath: Wallpapers.current || ""
        readonly property bool weActive: {
            if (!wallPath)
                return false;
            const slash = wallPath.lastIndexOf("/");
            if (slash < 0)
                return false;
            return CUtils.fileExists(wallPath.substring(0, slash) + "/project.json");
        }
        readonly property string weDir: weActive ? wallPath.substring(0, wallPath.lastIndexOf("/")) : ""
        readonly property bool isVideo: Wallpapers.isVideo(wallPath)
        readonly property bool isGif: wallPath.toLowerCase().endsWith(".gif")
        readonly property string currentSchemeName: (Colours.showPreview ? Colours["previewScheme"] : Colours.scheme) || ""
        readonly property string currentVariantName: (Colours.showPreview ? Colours["previewVariant"] : Colours.variant) || ""
        readonly property bool isDynamicScheme: currentSchemeName.startsWith("dynamic")
        readonly property bool isDynamicMonochrome: isDynamicScheme && currentVariantName === "monochrome"
        readonly property bool shouldRecolor: !!screenConfig.background.wallpaperRecolor && (!isDynamicScheme || isDynamicMonochrome)
        readonly property bool clockBlurNeeded: screenConfig.background.desktopClock.enabled && screenConfig.background.desktopClock.background.enabled && screenConfig.background.desktopClock.background.blur && !RuntimeState.gameMode
        readonly property bool visualiserActive: screenConfig.background.visualiser.enabled && !(RuntimeState.gameMode && GlobalConfig.utilities.gameMode.disableVisualizer) && (!screenConfig.background.visualiser.autoHide || ((Hypr.monitorFor(modelData)?.activeWorkspace?.toplevels?.values?.every(t => t.lastIpcObject?.floating)) ?? false)) // qmllint disable redundant-optional-chaining
        readonly property bool nonOverlayLyricsActive: screenConfig.background.desktopLyrics.enabled && !screenConfig.background.desktopLyrics.overlay && !(RuntimeState.gameMode && GlobalConfig.utilities.gameMode.disableDesktopLyrics)
        readonly property bool gpuWallpaperNeeded: screenConfig.background.wallpaperEnabled && !weActive && (isVideo || isGif || shouldRecolor)
        readonly property bool shmWallpaperActive: screenConfig.background.wallpaperEnabled && !weActive && !gpuWallpaperNeeded
        readonly property bool glNeeded: visualiserActive || nonOverlayLyricsActive || clockBlurNeeded || gpuWallpaperNeeded
        property bool glActive: glNeeded

        readonly property int clockBarZone: Visibilities.bars.get(modelData.name)?.exclusiveZone ?? (TokenConfig.sizes.bar.innerWidth + Math.max(screenConfig.appearance.padding.small, screenConfig.border.thickness))
        readonly property int clockBaseMargin: screenConfig.appearance.padding.extraLargeIncreased
        readonly property bool clockInvertColors: screenConfig.background.desktopClock.invertColors
        readonly property bool clockUseLightSet: Colours.light ? !clockInvertColors : clockInvertColors
        readonly property string barPos: screenConfig.bar.position

        onGlNeededChanged: {
            if (glNeeded) {
                glUnloadTimer.stop();
                glActive = true;
            } else {
                glUnloadTimer.restart();
            }
        }

        Timer {
            id: glUnloadTimer

            interval: 500
            onTriggered: {
                if (!bgScope.glNeeded) {
                    bgScope.glActive = false;
                    CUtils.trimMemory();
                }
            }
        }

        Process {
            id: weProc

            command: {
                let cmd = ["linux-wallpaperengine", "--screen-root", bgScope.modelData.name, "--layer", "background"];
                if (Wallpapers.weSilent) {
                    cmd.push("--silent");
                } else {
                    cmd.push("--volume", Math.round(Wallpapers.weVolume * 100).toString());
                }
                cmd.push(bgScope.weDir);
                return cmd;
            }
            running: bgScope.weActive && bgScope.weDir !== "" && bgScope.screenConfig.background.wallpaperEnabled
        }

        ShmWallpaper {
            active: bgScope.shmWallpaperActive
            screenName: bgScope.modelData.name
            source: bgScope.wallPath
            fallbackColor: Colours.palette.m3surfaceContainer
        }

        ShmClock {
            active: bgScope.screenConfig.background.desktopClock.enabled && !bgScope.clockBlurNeeded
            screenName: bgScope.modelData.name
            position: bgScope.screenConfig.background.desktopClock.position
            marginLeft: bgScope.barPos === "left" ? bgScope.clockBaseMargin + bgScope.clockBarZone : bgScope.clockBaseMargin
            marginRight: bgScope.barPos === "right" ? bgScope.clockBaseMargin + bgScope.clockBarZone : bgScope.clockBaseMargin
            marginTop: bgScope.barPos === "top" ? bgScope.clockBaseMargin + bgScope.clockBarZone : bgScope.clockBaseMargin
            marginBottom: bgScope.barPos === "bottom" ? bgScope.clockBaseMargin + bgScope.clockBarZone : bgScope.clockBaseMargin
            centerOffsetX: bgScope.barPos === "left" ? Math.round(bgScope.clockBarZone / 2) : (bgScope.barPos === "right" ? -Math.round(bgScope.clockBarZone / 2) : 0)
            centerOffsetY: bgScope.barPos === "top" ? Math.round(bgScope.clockBarZone / 2) : (bgScope.barPos === "bottom" ? -Math.round(bgScope.clockBarZone / 2) : 0)
            hourText: Time.hourStr
            minuteText: Time.minuteStr
            amPmText: Units.twelveHourClock ? Time.amPmStr : ""
            monthText: Time.format("MMMM").toUpperCase()
            dayText: Time.format("dd")
            weekdayText: Time.format("dddd")
            clockFont: GlobalConfig.appearance.font.clock || "Sans Serif"
            sansFont: GlobalConfig.appearance.font.body.family || "Sans Serif"
            clockScale: bgScope.screenConfig.background.desktopClock.scale
            headlineSize: GlobalConfig.appearance.font.headline.medium.size
            titleSize: GlobalConfig.appearance.font.title.medium.size
            bodySize: GlobalConfig.appearance.font.body.large.size
            primaryColor: bgScope.clockUseLightSet ? Colours.palette.m3primaryContainer : Colours.palette.m3primary
            secondaryColor: bgScope.clockUseLightSet ? Colours.palette.m3secondaryContainer : Colours.palette.m3secondary
            tertiaryColor: bgScope.clockUseLightSet ? Colours.palette.m3tertiaryContainer : Colours.palette.m3tertiary
            backgroundEnabled: bgScope.screenConfig.background.desktopClock.background.enabled
            backgroundColor: Colours.palette.m3surface
            backgroundOpacity: bgScope.screenConfig.background.desktopClock.background.opacity
            backgroundRadius: bgScope.screenConfig.appearance.rounding.extraLarge * bgScope.screenConfig.background.desktopClock.scale
            shadowEnabled: bgScope.screenConfig.background.desktopClock.shadow.enabled
            shadowColor: Colours.palette.m3shadow
            shadowOpacity: bgScope.screenConfig.background.desktopClock.shadow.opacity
            shadowBlur: bgScope.screenConfig.background.desktopClock.shadow.blur
        }

        Loader {
            id: glBgLoader

            active: bgScope.glActive
            sourceComponent: glBackgroundComp
        }

        Component {
            id: glBackgroundComp

            StyledWindow {
                id: win

                readonly property alias wallpaperLoader: wallpaper

                screen: bgScope.modelData
                name: "background"
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.layer: bgScope.shmWallpaperActive ? WlrLayer.Bottom : ((contentItem.Config.background.wallpaperEnabled && !(wallpaper.item && wallpaper.item.weActive)) ? WlrLayer.Background : WlrLayer.Bottom) // qmllint disable missing-property
                color: bgScope.shmWallpaperActive ? "transparent" : (contentItem.Config.background.wallpaperEnabled && !(wallpaper.item && wallpaper.item.weActive) ? "black" : "transparent") // qmllint disable missing-property
                surfaceFormat.opaque: false

                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true

                ShellState.ComponentRef {
                    screen: win.screen
                    slot: "background"
                    component: win
                }

                Item {
                    id: behindClock

                    anchors.fill: parent

                    Loader {
                        id: wallpaper

                        asynchronous: true

                        anchors.fill: parent
                        active: Config.background.wallpaperEnabled && (!bgScope.shmWallpaperActive || Config.background.visualiser.blur || bgScope.clockBlurNeeded)
                        opacity: (item && item.weActive) ? 0 : 1 // qmllint disable missing-property

                        sourceComponent: Wallpaper {
                            screen: bgScope.modelData
                        }
                    }

                    ShaderEffectSource {
                        id: hiddenWallSource

                        anchors.fill: parent
                        visible: false
                        sourceItem: bgScope.shmWallpaperActive && wallpaper.item ? wallpaper : null
                        hideSource: bgScope.shmWallpaperActive
                    }

                    Item {
                        id: visualiserHost

                        readonly property bool shouldShowVisualiser: Config.background.visualiser.enabled && !(RuntimeState.gameMode && GlobalConfig.utilities.gameMode.disableVisualizer) && (!Config.background.visualiser.autoHide || ((Hypr.monitorFor(bgScope.modelData)?.activeWorkspace?.toplevels?.values?.every(t => t.lastIpcObject?.floating)) ?? false)) // qmllint disable redundant-optional-chaining
                        property bool visualiserEnabled: Config.background.visualiser.enabled
                        property var item: null
                        property var component: null

                        function load(): void {
                            if (item)
                                return;
                            if (!component)
                                component = Qt.createComponent("Visualiser.qml");
                            if (component.status !== Component.Ready) {
                                console.warn("Failed to load background visualiser:", component.errorString());
                                return;
                            }
                            item = component.createObject(visualiserHost, {
                                screen: bgScope.modelData,
                                wallpaper: bgScope.shmWallpaperActive ? hiddenWallSource : wallpaper
                            });
                            if (item) {
                                item.anchors.fill = visualiserHost;
                                item.wallpaper = Qt.binding(() => bgScope.shmWallpaperActive ? hiddenWallSource : wallpaper);
                            }
                        }

                        function unload(): void {
                            if (item) {
                                item.destroy();
                                item = null;
                            }
                            component = null;
                        }

                        anchors.fill: parent
                        z: 2
                        visible: visualiserEnabled

                        onVisualiserEnabledChanged: {
                            if (!visualiserEnabled)
                                unload();
                            else if (shouldShowVisualiser)
                                load();
                        }

                        onShouldShowVisualiserChanged: {
                            if (shouldShowVisualiser)
                                load();
                        }

                        Component.onCompleted: {
                            if (shouldShowVisualiser)
                                load();
                        }
                    }
                }

                Item {
                    id: clockLoader

                    readonly property int clockBarZone: Visibilities.bars.get(bgScope.modelData.name)?.exclusiveZone ?? (Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness))
                    readonly property int clockBaseMargin: Tokens.padding.extraLargeIncreased

                    property bool active: Config.background.desktopClock.enabled && bgScope.clockBlurNeeded
                    property var item: null
                    property var component: null

                    function load(): void {
                        if (item || !active)
                            return;
                        if (!component)
                            component = Qt.createComponent("DesktopClock.qml");
                        if (component.status !== Component.Ready) {
                            console.warn("Failed to load desktop clock:", component.errorString());
                            return;
                        }
                        item = component.createObject(clockLoader, {
                            wallpaper: behindClock,
                            absX: clockLoader.x,
                            absY: clockLoader.y
                        });
                        if (!item)
                            return;
                        item.wallpaper = behindClock;
                        item.absX = Qt.binding(() => clockLoader.x);
                        item.absY = Qt.binding(() => clockLoader.y);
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

                    anchors.margins: clockBaseMargin
                    anchors.leftMargin: Config.bar.position === "left" ? clockBaseMargin + clockBarZone : clockBaseMargin
                    anchors.rightMargin: Config.bar.position === "right" ? clockBaseMargin + clockBarZone : clockBaseMargin
                    anchors.topMargin: Config.bar.position === "top" ? clockBaseMargin + clockBarZone : clockBaseMargin
                    anchors.bottomMargin: Config.bar.position === "bottom" ? clockBaseMargin + clockBarZone : clockBaseMargin

                    anchors.horizontalCenterOffset: {
                        if (Config.bar.position === "left")
                            return clockBarZone / 2;
                        if (Config.bar.position === "right")
                            return -clockBarZone / 2;
                        return 0;
                    }
                    anchors.verticalCenterOffset: {
                        if (Config.bar.position === "top")
                            return clockBarZone / 2;
                        if (Config.bar.position === "bottom")
                            return -clockBarZone / 2;
                        return 0;
                    }

                    state: Config.background.desktopClock.position
                    states: [
                        State {
                            name: "top-left"

                            AnchorChanges {
                                target: clockLoader
                                anchors.top: parent.top
                                anchors.left: parent.left
                            }
                        },
                        State {
                            name: "top-center"

                            AnchorChanges {
                                target: clockLoader
                                anchors.top: parent.top
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        },
                        State {
                            name: "top-right"

                            AnchorChanges {
                                target: clockLoader
                                anchors.top: parent.top
                                anchors.right: parent.right
                            }
                        },
                        State {
                            name: "middle-left"

                            AnchorChanges {
                                target: clockLoader
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                            }
                        },
                        State {
                            name: "middle-center"

                            AnchorChanges {
                                target: clockLoader
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        },
                        State {
                            name: "middle-right"

                            AnchorChanges {
                                target: clockLoader
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.right: parent.right
                            }
                        },
                        State {
                            name: "bottom-left"

                            AnchorChanges {
                                target: clockLoader
                                anchors.bottom: parent.bottom
                                anchors.left: parent.left
                            }
                        },
                        State {
                            name: "bottom-center"

                            AnchorChanges {
                                target: clockLoader
                                anchors.bottom: parent.bottom
                                anchors.horizontalCenter: parent.horizontalCenter
                            }
                        },
                        State {
                            name: "bottom-right"

                            AnchorChanges {
                                target: clockLoader
                                anchors.bottom: parent.bottom
                                anchors.right: parent.right
                            }
                        }
                    ]

                    transitions: Transition {
                        AnchorAnim {}
                    }
                }

                Item {
                    id: lyricsLoader

                    readonly property int lyricsBarZone: Visibilities.bars.get(bgScope.modelData.name)?.exclusiveZone ?? (Tokens.sizes.bar.innerWidth + Math.max(Tokens.padding.small, Config.border.thickness))
                    readonly property int lyricsBaseMargin: Tokens.padding.large * 2

                    property bool active: Config.background.desktopLyrics.enabled && !Config.background.desktopLyrics.overlay && !(RuntimeState.gameMode && GlobalConfig.utilities.gameMode.disableDesktopLyrics)
                    property var item: null
                    property var component: null

                    function load(): void {
                        if (item || !active)
                            return;
                        if (!component)
                            component = Qt.createComponent("DesktopLyrics.qml");
                        if (component.status !== Component.Ready) {
                            console.warn("Failed to load desktop lyrics:", component.errorString());
                            return;
                        }
                        item = component.createObject(lyricsLoader, {
                            screen: bgScope.modelData,
                            wallpaper: behindClock,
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
    }
}
