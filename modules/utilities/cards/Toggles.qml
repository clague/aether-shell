pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Bluetooth
import Aether.Components
import Aether.Config
import Aether.I18n
import Aether.Plugins
import Aether.State
import qs.components
import qs.components.controls
import qs.services
import qs.services.cold
import qs.modules.background
import qs.modules.bar.popouts as BarPopouts

StyledRect {
    id: root

    required property ScreenState screenState
    required property BarPopouts.Wrapper popouts

    readonly property var quickToggles: {
        const seenIds = new Set();
        return Config.utilities.quickToggles.values.filter(item => {
            if (!item.enabled || seenIds.has(item.id))
                return false;
            if (seenIds.has(item.id))
                return false;
            seenIds.add(item.id);
            if (item.id === "vpn")
                return GlobalConfig.utilities.vpn.selectedProvider.length > 0;

            return true;
        });
    }

    readonly property int splitIndex: Math.ceil(quickToggles.length / 2)
    readonly property bool needExtraRow: quickToggles.length > 6

    implicitHeight: layout.implicitHeight + Tokens.padding.extraLargeIncreased

    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        StyledText {
            text: Tr.tr("Quick toggles")
            font: Tokens.font.body.medium
        }

        QuickToggleRow {
            model: root.needExtraRow ? root.quickToggles.slice(0, root.splitIndex) : root.quickToggles
        }

        QuickToggleRow {
            visible: root.needExtraRow
            model: root.needExtraRow ? root.quickToggles.slice(root.splitIndex) : []
        }
    }

    component QuickToggleRow: ButtonRow {
        property alias model: repeater.model

        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        Repeater {
            id: repeater

            delegate: DelegateChooser {
                role: "id"

                DelegateChoice {
                    roleValue: "wifi"
                    delegate: Toggle {
                        icon: "wifi"
                        checked: Nmcli.wifiEnabled
                        onClicked: Nmcli.toggleWifi()
                    }
                }
                DelegateChoice {
                    roleValue: "bluetooth"
                    delegate: Toggle {
                        icon: "bluetooth"
                        checked: Bluetooth.defaultAdapter?.enabled ?? false
                        onClicked: {
                            const adapter = Bluetooth.defaultAdapter;
                            if (adapter)
                                adapter.enabled = !adapter.enabled;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "mic"
                    delegate: Toggle {
                        icon: "mic"
                        checked: !Audio.sourceMuted
                        onClicked: {
                            const audio = Audio.source?.audio;
                            if (audio)
                                audio.muted = !audio.muted;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "settings"
                    delegate: Toggle {
                        icon: "settings"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        isToggle: false
                        onClicked: {
                            root.screenState.utilities = false;
                            NexusTarget.createWindow();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "gameMode"
                    delegate: Toggle {
                        icon: "gamepad"
                        checked: RuntimeState.gameMode
                        onClicked: RuntimeState.gameMode = !RuntimeState.gameMode
                    }
                }
                // TODO(T7-deferred): upstream's wallpaperPlaying toggle pauses the C++ Visual
                // engine that this tree does not ship yet; until the MiDnight video wallpaper
                // engine is replaced upstream's entry is not offered.
                DelegateChoice {
                    roleValue: "dnd"
                    delegate: Toggle {
                        icon: "notifications_off"
                        checked: PersistentState.doNotDisturb
                        onClicked: PersistentState.doNotDisturb = !PersistentState.doNotDisturb
                    }
                }
                DelegateChoice {
                    roleValue: "vpn"
                    delegate: Toggle {
                        icon: "vpn_key"
                        checked: VPN.connected && VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        enabled: !VPN.connecting && !VPN.disconnecting
                        isToggle: VPN.status.state !== "needs-auth" && VPN.status.state !== "error"
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        onClicked: VPN.toggle()
                    }
                }
                DelegateChoice {
                    roleValue: "quickshare"
                    delegate: Toggle {
                        icon: "near_me"
                        checked: QuickShare.isEnabled
                        onClicked: {
                            const newState = !QuickShare.isEnabled;
                            QuickShare.setEnabled(newState);
                            QuickShare.setVisible(newState);
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "badapple"
                    delegate: Toggle {
                        icon: "nutrition"
                        isToggle: false
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        onClicked: {
                            if (BadApplePlayer.shouldPlay)
                                BadApplePlayer.stop();
                            else
                                BadApplePlayer.play();
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "wallpaper"
                    delegate: Toggle {
                        icon: "wallpaper"
                        isToggle: false
                        inactiveOnColour: Colours.palette.m3onSurfaceVariant
                        onClicked: {
                            Visibilities.launcherInitialSearch = `${GlobalConfig.launcher.actionPrefix}wallpaper `;
                            const visibilities = Visibilities.getForActive();
                            if (!visibilities)
                                return;
                            visibilities.launcher = true;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "pauseWallpaper"
                    delegate: Toggle {
                        id: pauseWallpaperToggle

                        icon: "pause"
                        isToggle: true

                        checked: WallpaperPauser.manualPause || (Config.background && Config.background.videoWallpaperPaused)
                        onClicked: {
                            const newVal = !checked;
                            GlobalConfig.background.videoWallpaperPaused = newVal;
                            WallpaperPauser.manualPause = newVal;
                        }
                    }
                }
                DelegateChoice {
                    roleValue: "pipPause"
                    delegate: Toggle {
                        icon: "picture_in_picture_alt"
                        isToggle: true

                        Component.onCompleted: checked = Qt.binding(() => GlobalConfig.services.pipPaused)
                        onClicked: {
                            GlobalConfig.services.pipPaused = !GlobalConfig.services.pipPaused;
                        }
                    }
                }
                // Fallback: an id no built-in choice matched is looked up among the installed
                // plugins' quick-toggle entry points, so a plugin toggle only needs to be named
                // in the quick toggles config to appear here.
                DelegateChoice {
                    delegate: EntryPointLoader {
                        id: entryLoader

                        required property var modelData

                        // qmllint disable missing-property
                        readonly property bool fillWidth: item?.fillWidth ?? true
                        readonly property bool shapeMorph: item?.shapeMorph ?? true
                        readonly property real shapeMorphExpansion: item?.shapeMorphExpansion ?? 0
                        // qmllint enable missing-property

                        entryPoint: {
                            const id = modelData.id;
                            const entry = Plugins.entryPoints(EntryPointType.QuickToggle).find(e => e.properties.name === id);
                            if (!entry)
                                console.warn("No plugin entry point found for", id);
                            return entry;
                        }
                    }
                }
            }
        }
    }

    component Toggle: IconButton {
        inactiveColour: Colours.layer(Colours.palette.m3surfaceContainerHighest, 2)
        fillWidth: true
        isToggle: true
        isRound: true
        shapeMorph: true
    }
}
