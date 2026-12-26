pragma Singleton

import ".."
import QtQuick
import Quickshell
import Aether.Config
import Aether.I18n
import Aether.Services
import qs.services
import qs.utils

Searcher {
    id: root

    function transformSearch(search: string): string {
        return search.slice(GlobalConfig.launcher.actionPrefix.length);
    }

    list: variants.instances
    useFuzzy: GlobalConfig.launcher.useFuzzy.actions

    Variants {
        id: variants

        model: {
            const enableDangerous = GlobalConfig.launcher.enableDangerousActions;
            return GlobalConfig.launcher.actions.values.filter(a => a.enabled && (enableDangerous || !a.dangerous));
        }

        Action {}
    }

    component Action: QtObject {
        required property var modelData
        readonly property string name: modelData.name ? Tr.trMarked(modelData.name) : Tr.trCtx("Unnamed", "launcher action with no name")
        readonly property string desc: modelData.description ? Tr.trMarked(modelData.description) : Tr.trCtx("No description", "launcher action with no description")
        readonly property string icon: modelData.icon ?? "help_outline"
        readonly property list<string> command: modelData.command ?? []
        readonly property bool enabled: modelData.enabled ?? true
        readonly property bool dangerous: modelData.dangerous ?? false

        function onClicked(list: AppList): void {
            if (command.length === 0)
                return;

            if (command[0] === "toggleTransparency" || (command[0] === "autocomplete" && command[1] === "transparency")) {
                list.screenState.launcher = false;
                Colours.toggleTransparency(true);
            } else if (GlobalConfig.aether.variants.clipboard === AetherVariant.Op && (command[0] === "clipboard" || (command[0] === "autocomplete" && command[1] === "clipboard"))) {
                list.screenState.launcher = false;
                Visibilities.initialClipboardTab = "clipboard";
                list.screenState.clipboard = true;
            } else if (command[0] === "autocomplete" && command.length > 1) {
                if (command[1] === "calc" && GlobalConfig.launcher.calcPrefix)
                    list.search.text = GlobalConfig.launcher.calcPrefix;
                else
                    list.search.text = `${GlobalConfig.launcher.actionPrefix}${command[1]} `;
            } else if (command[0] === "setMode" && command.length > 1) {
                list.screenState.launcher = false;
                Colours.setMode(command[1]);
            } else if (command[0] === "nexus") {
                // Nexus lives in this same instance, so open it here. Going out through the
                // CLI's `shell nexus open` sends the call to whichever config the name
                // resolves to -- not necessarily the one the launcher is running in. See T53.
                list.screenState.launcher = false;
                NexusTarget.createWindow();
            } else {
                list.screenState.launcher = false;
                if (!SessionManager.exec(command))
                    Quickshell.execDetached(command);
            }
        }
    }
}
