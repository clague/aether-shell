pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.controls
import qs.components.effects
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    // Notification fullscreen visibility, ordered to match config::NotifsFullscreen (On, Off)
    readonly property list<MenuItem> notifFullscreenItems: [
        MenuItem {
            text: Tr.trCtx("On", "show notifications over fullscreen apps")
            icon: "notifications"
        },
        MenuItem {
            text: Tr.trCtx("Off", "show notifications over fullscreen apps")
            icon: "notifications_off"
        }
    ]

    // Toast fullscreen visibility, mapped to GlobalConfig.utilities.toasts.fullscreen
    readonly property list<MenuItem> toastFullscreenItems: [
        MenuItem {
            text: Tr.trCtx("Off", "show toasts over fullscreen apps")
            icon: "notifications_off"
        },
        MenuItem {
            text: Tr.trCtx("Important", "show toasts over fullscreen apps: important ones only")
            icon: "priority_high"
        },
        MenuItem {
            text: Tr.trCtx("On", "show toasts over fullscreen apps")
            icon: "notifications"
        }
    ]
    readonly property list<string> toastFullscreenValues: ["off", "important", "all"]

    title: Tr.tr("Notifications")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        // Notifications
        SectionHeader {
            first: true
            text: Tr.tr("Notifications")
        }

        SelectRow {
            first: true
            label: Tr.tr("Show notifications in fullscreen")
            subtext: Tr.tr("Whether notifications appear over fullscreen apps")
            configNode: root.targetConfig.notifs
            propertyName: "fullscreen"
            menuItems: root.notifFullscreenItems
            active: root.notifFullscreenItems[root.targetConfig.notifs.fullscreen]
            onSelected: item => {
                root.targetConfig.notifs.fullscreen = root.notifFullscreenItems.indexOf(item);
            }
        }

        ToggleRow {
            text: Tr.tr("Expire automatically")
            subtext: Tr.tr("Dismiss notifications after their timeout")
            configNode: root.targetConfig.notifs
            propertyName: "expire"
            checked: root.targetConfig.notifs.expire
            onToggled: {
                root.targetConfig.notifs.expire = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Open expanded")
            subtext: Tr.tr("Show notifications expanded by default")
            configNode: root.targetConfig.notifs
            propertyName: "openExpanded"
            checked: root.targetConfig.notifs.openExpanded
            onToggled: {
                root.targetConfig.notifs.openExpanded = checked;
            }
        }

        StepperRow {
            label: Tr.tr("Default timeout")
            subtext: Tr.tr("Time before a notification dismisses (ms)")
            configNode: root.targetConfig.notifs
            propertyName: "defaultExpireTimeout"
            value: root.targetConfig.notifs.defaultExpireTimeout
            from: 1000
            to: 60000
            stepSize: 500
            onMoved: v => {
                root.targetConfig.notifs.defaultExpireTimeout = Math.round(v);
            }
        }

        StepperRow {
            last: true
            label: Tr.tr("Group preview count")
            subtext: Tr.tr("Notifications shown per group before collapsing")
            configNode: root.targetConfig.notifs
            propertyName: "groupPreviewNum"
            value: root.targetConfig.notifs.groupPreviewNum
            from: 1
            to: 10
            stepSize: 1
            onMoved: v => {
                root.targetConfig.notifs.groupPreviewNum = Math.round(v);
            }
        }

        // App notifications
        SectionHeader {
            text: Tr.tr("App notifications")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.small
            Layout.bottomMargin: Tokens.spacing.extraSmall
            text: Tr.tr("Manage permissions and popups for individual applications.")
            color: Colours.palette.m3outline
            font: Tokens.font.body.small
            wrapMode: Text.WordWrap
        }

        ItemList {
            id: appNotifList

            first: true
            last: true
            showList: true
            placeholderIcon: "notifications_paused"
            placeholderText: Tr.tr("No apps have sent notifications yet")
            color: list.count === 0 ? Colours.tPalette.m3surfaceContainer : "transparent"
            list.spacing: Tokens.spacing.extraSmall / 2

            model: ScriptModel {
                values: [...Notifs.knownApps]
            }

            delegate: ConnectedRect {
                id: appCard

                required property var modelData
                required property int index

                readonly property string appName: modelData.appName
                readonly property string appIcon: modelData.appIcon
                readonly property bool appEnabled: modelData.enabled
                readonly property bool appPopups: modelData.popups

                anchors.left: appNotifList.list.contentItem.left
                anchors.right: appNotifList.list.contentItem.right
                implicitHeight: cardLayout.implicitHeight + Tokens.padding.medium * 2
                color: Colours.tPalette.m3surfaceContainerLow

                RowLayout {
                    id: cardLayout

                    anchors.fill: parent
                    anchors.margins: Tokens.padding.medium
                    anchors.leftMargin: Tokens.padding.largeIncreased
                    anchors.rightMargin: Tokens.padding.largeIncreased
                    spacing: Tokens.spacing.medium

                    StyledRect {
                        implicitWidth: 36
                        implicitHeight: 36
                        radius: Tokens.rounding.small
                        color: appCard.appEnabled ? Colours.palette.m3secondaryContainer : Colours.tPalette.m3surfaceContainerHigh

                        Loader {
                            anchors.centerIn: parent
                            sourceComponent: {
                                const path = Quickshell.iconPath(appCard.appIcon || appCard.appName.toLowerCase());
                                return path ? appIconComp : fallbackIconComp;
                            }
                        }

                        Component {
                            id: appIconComp

                            ColouredIcon {
                                implicitSize: 22
                                source: Quickshell.iconPath(appCard.appIcon || appCard.appName.toLowerCase())
                                colour: appCard.appEnabled ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                            }
                        }

                        Component {
                            id: fallbackIconComp

                            MaterialIcon {
                                text: "apps"
                                color: appCard.appEnabled ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
                                fontStyle: Tokens.font.icon.small
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0

                        StyledText {
                            Layout.fillWidth: true
                            text: appCard.appName
                            font: Tokens.font.body.medium
                            color: appCard.appEnabled ? Colours.palette.m3onSurface : Colours.palette.m3onSurfaceVariant
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            text: !appCard.appEnabled ? Tr.tr("Notifications blocked") : appCard.appPopups ? Tr.tr("Allowed • Popups enabled") : Tr.tr("Silent • Notification center only")
                            font: Tokens.font.body.small
                            color: Colours.palette.m3outline
                            elide: Text.ElideRight
                        }
                    }

                    IconButton {
                        visible: appCard.appEnabled
                        icon: appCard.appPopups ? "featured_play_list" : "do_not_disturb_on"
                        type: appCard.appPopups ? IconButton.Tonal : IconButton.Text
                        onClicked: Notifs.setAppPopups(appCard.appName, !appCard.appPopups)
                    }

                    StyledSwitch {
                        checked: appCard.appEnabled
                        onToggled: Notifs.setAppEnabled(appCard.appName, checked)
                    }
                }
            }
        }

        // Toasts
        SectionHeader {
            text: Tr.tr("Toasts")
        }

        SelectRow {
            first: true
            label: Tr.tr("Show toasts in fullscreen")
            subtext: Tr.tr("Whether toasts appear over fullscreen apps")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "fullscreen"
            menuItems: root.toastFullscreenItems
            active: root.toastFullscreenItems[Math.max(0, root.toastFullscreenValues.indexOf(root.targetConfig.utilities.toasts.fullscreen))]
            onSelected: item => {
                root.targetConfig.utilities.toasts.fullscreen = root.toastFullscreenValues[root.toastFullscreenItems.indexOf(item)];
            }
        }

        StepperRow {
            label: Tr.tr("Visible toasts")
            subtext: Tr.tr("Maximum number of toasts shown at once")
            configNode: root.targetConfig.utilities
            propertyName: "maxToasts"
            value: root.targetConfig.utilities.maxToasts
            from: 1
            to: 10
            stepSize: 1
            onMoved: v => {
                root.targetConfig.utilities.maxToasts = Math.round(v);
            }
        }

        ToggleRow {
            text: Tr.tr("Toast transparency")
            subtext: Tr.tr("Apply transparency and blur to toast notifications")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "transparency"
            checked: root.targetConfig.utilities.toasts.transparency
            onToggled: {
                root.targetConfig.utilities.toasts.transparency = checked;
            }
        }

        SliderRow {
            last: true
            label: Tr.tr("Base transparency")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "transparencyBase"
            valueLabel: Math.round(value * 100) + "%"
            value: root.targetConfig.utilities.toasts.transparencyBase
            enabled: root.targetConfig.utilities.toasts.transparency
            onMoved: v => {
                root.targetConfig.utilities.toasts.transparencyBase = v;
            }
        }

        // Toast events
        SectionHeader {
            text: Tr.tr("Toast events")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Charging changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "chargingChanged"
            checked: root.targetConfig.utilities.toasts.chargingChanged
            onToggled: {
                root.targetConfig.utilities.toasts.chargingChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Game mode changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "gameModeChanged"
            checked: root.targetConfig.utilities.toasts.gameModeChanged
            onToggled: {
                root.targetConfig.utilities.toasts.gameModeChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Do not disturb changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "dndChanged"
            checked: root.targetConfig.utilities.toasts.dndChanged
            onToggled: {
                root.targetConfig.utilities.toasts.dndChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Audio output changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "audioOutputChanged"
            checked: root.targetConfig.utilities.toasts.audioOutputChanged
            onToggled: {
                root.targetConfig.utilities.toasts.audioOutputChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Audio input changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "audioInputChanged"
            checked: root.targetConfig.utilities.toasts.audioInputChanged
            onToggled: {
                root.targetConfig.utilities.toasts.audioInputChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Caps lock changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "capsLockChanged"
            checked: root.targetConfig.utilities.toasts.capsLockChanged
            onToggled: {
                root.targetConfig.utilities.toasts.capsLockChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Num lock changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "numLockChanged"
            checked: root.targetConfig.utilities.toasts.numLockChanged
            onToggled: {
                root.targetConfig.utilities.toasts.numLockChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Keyboard layout changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "kbLayoutChanged"
            checked: root.targetConfig.utilities.toasts.kbLayoutChanged
            onToggled: {
                root.targetConfig.utilities.toasts.kbLayoutChanged = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("VPN changes")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "vpnChanged"
            checked: root.targetConfig.utilities.toasts.vpnChanged
            onToggled: {
                root.targetConfig.utilities.toasts.vpnChanged = checked;
            }
        }

        ToggleRow {
            last: true
            text: Tr.tr("Now playing")
            configNode: root.targetConfig.utilities.toasts
            propertyName: "nowPlaying"
            checked: root.targetConfig.utilities.toasts.nowPlaying
            onToggled: {
                root.targetConfig.utilities.toasts.nowPlaying = checked;
            }
        }

        SectionHeader {
            text: Tr.tr("Per-app silencing")
        }

        // Silencing is stored with the notification sounds it mutes, which is why it lives on the
        // Audio page; the notification page is where someone looks for it.
        NavRow {
            first: true
            last: true
            icon: "volume_off"
            text: Tr.tr("Notification silencing")
            trailingIcon: "north_east"
            subtext: Tr.tr("Mute notification sounds for individual apps")
            onClicked: root.nState.openPageByKey("audio", 0, "Notification silencing")
        }
    }
}
