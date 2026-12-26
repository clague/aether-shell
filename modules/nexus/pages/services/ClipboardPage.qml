import QtQuick
import QtQuick.Layouts
import Aether.Config
import Aether.I18n
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    // Ordered to match config::AetherVariant (Midnight, Op)
    readonly property list<MenuItem> viewItems: [
        MenuItem {
            text: Tr.tr("Launcher panel")
        },
        MenuItem {
            text: Tr.tr("Native window")
        }
    ]

    title: Tr.tr("Clipboard")

    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Implementation")
        }

        SelectRow {
            first: true
            last: true
            label: Tr.tr("Clipboard implementation")
            subtext: Tr.tr("Use the launcher clipboard list or the standalone clipboard window")
            configNode: GlobalConfig.aether.variants
            propertyName: "clipboard"
            menuItems: root.viewItems
            active: root.viewItems[GlobalConfig.aether.variants.clipboard === AetherVariant.Op ? 1 : 0]
            onSelected: item => {
                GlobalConfig.aether.variants.clipboard = root.viewItems.indexOf(item) === 1 ? AetherVariant.Op : AetherVariant.Midnight;
            }
        }

        SectionHeader {
            text: Tr.tr("Behaviour")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Show keyboard hints")
            subtext: Tr.tr("Display the shortcut guide at the bottom of the clipboard window")
            checked: ClipboardSettings.showInstructions
            onToggled: {
                ClipboardSettings.showInstructions = checked;
                ClipboardSettings.save();
            }
        }

        ToggleRow {
            text: Tr.tr("Clear search on close")
            subtext: Tr.tr("Reset the search field whenever the clipboard closes")
            checked: ClipboardSettings.autoClearSearch
            onToggled: {
                ClipboardSettings.autoClearSearch = checked;
                ClipboardSettings.save();
            }
        }

        ToggleRow {
            text: Tr.tr("Auto-focus search")
            subtext: Tr.tr("Focus the search field when the clipboard opens")
            checked: ClipboardSettings.autoFocusSearch
            onToggled: {
                ClipboardSettings.autoFocusSearch = checked;
                ClipboardSettings.save();
            }
        }

        SliderRow {
            last: true
            icon: "image"
            label: Tr.tr("Image preview height")
            valueLabel: `${ClipboardSettings.imageCardHeight} px`
            value: (ClipboardSettings.imageCardHeight - 80) / 160
            onMoved: v => {
                ClipboardSettings.imageCardHeight = Math.max(80, Math.min(240, Math.round(80 + v * 160)));
                ClipboardSettings.save();
            }
        }

        SectionHeader {
            text: Tr.tr("History & storage")
        }

        SliderRow {
            first: true
            icon: "history"
            label: Tr.tr("History items loaded")
            valueLabel: Tr.tr("%1 items").arg(ClipboardSettings.maxHistory)
            value: (ClipboardSettings.maxHistory - 20) / 980
            onMoved: v => {
                ClipboardSettings.maxHistory = Math.max(20, Math.min(1000, Math.round((20 + v * 980) / 10) * 10));
                ClipboardSettings.save();
            }
        }

        RowButton {
            icon: "cached"
            text: Tr.tr("Clear thumbnail cache")
            subtext: Tr.tr("Delete cached image previews from the clipboard cache")
            onClicked: ClipboardSettings.clearCache()
        }

        RowButton {
            last: true
            icon: "delete_sweep"
            text: Tr.tr("Wipe clipboard history")
            subtext: Tr.tr("Permanently delete all stored history entries from cliphist")
            onClicked: ClipboardSettings.wipeHistory()
        }

        SectionHeader {
            text: Tr.tr("Keyboard shortcuts")
        }

        InfoRow {
            first: true
            icon: "keyboard"
            label: Tr.tr("Toggle clipboard")
            subtext: Tr.tr("Global keybinding to open or close the clipboard manager")
            value: "Super + V"
        }

        InfoRow {
            icon: "swap_vert"
            label: Tr.tr("Navigate list")
            subtext: Tr.tr("Move the selection up and down")
            value: "↑ / ↓"
        }

        InfoRow {
            icon: "keyboard_return"
            label: Tr.tr("Copy selection")
            subtext: Tr.tr("Copy the selected item and close the clipboard")
            value: "Enter"
        }

        InfoRow {
            last: true
            icon: "close"
            label: Tr.tr("Close")
            subtext: Tr.tr("Clear the search or dismiss the clipboard window")
            value: "Escape"
        }
    }
}
