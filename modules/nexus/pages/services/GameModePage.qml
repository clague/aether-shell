import QtQuick
import QtQuick.Layouts
import Aether.Config
import Aether.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    function gameModeOption(key: string, fallback: var): var {
        const options = root.targetConfig.utilities.gameMode.options;
        if (options && Object.prototype.hasOwnProperty.call(options, key))
            return options[key];
        return fallback;
    }

    function setGameModeOptions(entries: var, enabled: bool): void {
        const options = Object.assign({}, root.targetConfig.utilities.gameMode.options ?? {});
        for (const key of Object.keys(entries)) {
            if (enabled)
                options[key] = entries[key];
            else
                delete options[key];
        }
        root.targetConfig.utilities.gameMode.options = options;
    }

    title: Tr.tr("Game mode")
    isSubPage: true

    ColumnLayout {
        id: layout

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Auto-enable rules")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Enable automatically")
            subtext: Tr.tr("Turn on game mode when a target window is focused or running")
            configNode: root.targetConfig.utilities.gameMode
            propertyName: "autoEnable"
            checked: root.targetConfig.utilities.gameMode.autoEnable
            onToggled: {
                root.targetConfig.utilities.gameMode.autoEnable = checked;
            }
        }

        NavRow {
            last: true
            icon: "ads_click"
            text: Tr.tr("Target windows")
            subtext: Tr.tr("Add or remove auto-enable targets")
            onClicked: root.nState.openSubPage(3)
        }

        SectionHeader {
            text: Tr.tr("Hyprland overrides")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Disable animations")
            checked: root.gameModeOption("animations:enabled", 1) === 0
            onToggled: root.setGameModeOptions({
                "animations:enabled": 0
            }, checked)
        }
        ToggleRow {
            text: Tr.tr("Disable blur")
            checked: root.gameModeOption("decoration:blur:enabled", 1) === 0
            onToggled: root.setGameModeOptions({
                "decoration:blur:enabled": 0
            }, checked)
        }
        ToggleRow {
            text: Tr.tr("Disable gaps and rounding")
            checked: root.gameModeOption("decoration:rounding", 1) === 0
            onToggled: root.setGameModeOptions({
                "general:gaps_in": 0,
                "general:gaps_out": 0,
                "general:border_size": 1,
                "decoration:rounding": 0
            }, checked)
        }
        ToggleRow {
            text: Tr.tr("Disable shadows")
            checked: root.gameModeOption("decoration:shadow:enabled", 1) === 0
            onToggled: root.setGameModeOptions({
                "decoration:shadow:enabled": 0
            }, checked)
        }
        ToggleRow {
            text: Tr.tr("Disable window transparency")
            last: true
            checked: root.gameModeOption("decoration:active_opacity", 0) === 1
            onToggled: root.setGameModeOptions({
                "decoration:active_opacity": 1,
                "decoration:inactive_opacity": 1,
                "decoration:fullscreen_opacity": 1
            }, checked)
        }

        SectionHeader {
            text: Tr.tr("Feature overrides")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Disable shell transparency")
            configNode: root.targetConfig.utilities.gameMode
            propertyName: "disableShellTransparency"
            checked: root.targetConfig.utilities.gameMode.disableShellTransparency
            onToggled: {
                root.targetConfig.utilities.gameMode.disableShellTransparency = checked;
            }
        }
        ToggleRow {
            text: Tr.tr("Disable toast notifications transparency")
            configNode: root.targetConfig.utilities.gameMode
            propertyName: "disableToastTransparency"
            checked: root.targetConfig.utilities.gameMode.disableToastTransparency
            onToggled: {
                root.targetConfig.utilities.gameMode.disableToastTransparency = checked;
            }
        }
        ToggleRow {
            text: Tr.tr("Disable desktop lyrics")
            configNode: root.targetConfig.utilities.gameMode
            propertyName: "disableDesktopLyrics"
            checked: root.targetConfig.utilities.gameMode.disableDesktopLyrics
            onToggled: {
                root.targetConfig.utilities.gameMode.disableDesktopLyrics = checked;
            }
        }
        ToggleRow {
            text: Tr.tr("Disable visualizer")
            configNode: root.targetConfig.utilities.gameMode
            propertyName: "disableVisualizer"
            checked: root.targetConfig.utilities.gameMode.disableVisualizer
            onToggled: {
                root.targetConfig.utilities.gameMode.disableVisualizer = checked;
            }
        }
        ToggleRow {
            text: Tr.tr("Disable shimeji pets")
            last: true
            configNode: root.targetConfig.utilities.gameMode
            propertyName: "disableShimeji"
            checked: root.targetConfig.utilities.gameMode.disableShimeji
            onToggled: {
                root.targetConfig.utilities.gameMode.disableShimeji = checked;
            }
        }
    }
}
