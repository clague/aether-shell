pragma ComponentBehavior: Bound

import QtQuick
import Aether
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    required property ScreenState screenState
    required property var panels
    required property real maxHeight

    readonly property int padding: Tokens.padding.large
    readonly property int rounding: Tokens.rounding.extraLarge

    function focusSearch(): void {
        if (!root.screenState?.launcher || !search)
            return;
        const w = root.Window.window;
        if (w && !w.active && typeof w.requestActivate === "function")
            w.requestActivate();
        search.forceActiveFocus();
    }

    implicitWidth: listWrapper.width + padding * 2
    implicitHeight: search.height + listWrapper.height + padding + search.anchors.bottomMargin

    Window.onActiveChanged: {
        if (Window.active)
            root.focusSearch();
    }

    SearchBar {
        id: search

        objectName: "launcherSearch"

        // Set before the list is built so the first frame is already the requested mode
        // instead of the default app list. Component.onCompleted below takes over the text.
        text: Visibilities.launcherInitialSearch

        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: root.padding
        anchors.bottomMargin: CUtils.clamp(root.padding - Config.border.thickness, 0, root.padding)

        topPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)
        bottomPadding: Math.round((Tokens.padding.medium + Tokens.padding.large) / 2)

        placeholderText: Tr.tr("\"%1\" commands · \"%2\" calc · \"%3\" ask AI").arg(GlobalConfig.launcher.actionPrefix).arg(GlobalConfig.launcher.calcPrefix).arg(GlobalConfig.launcher.aiPrefix)

        onAccepted: {
            const calcPrefix = GlobalConfig.launcher.calcPrefix;
            const aiPrefix = GlobalConfig.launcher.aiPrefix;
            if (aiPrefix && text.startsWith(aiPrefix)) {
                list.currentList?.openAiPrompt(text.slice(aiPrefix.length).trim());
                return;
            }

            const currentItem = list.currentList?.currentItem;
            if (currentItem) {
                if (list.showWallpapers) {
                    if (Colours.scheme === "dynamic" && currentItem.modelData.path !== Wallpapers.actualCurrent)
                        Wallpapers.previewColourLock = true;
                    Wallpapers.setWallpaper(currentItem.modelData.path);
                    root.screenState.launcher = false;
                } else if ((calcPrefix && text.startsWith(calcPrefix)) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}calc `)) {
                    if (typeof currentItem.onClicked === "function")
                        currentItem.onClicked();
                } else if (text.startsWith(GlobalConfig.launcher.actionPrefix)) {
                    if (text.startsWith(`${GlobalConfig.launcher.actionPrefix}emoji `) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}clipboard `) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}windows `) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}keybinds `) || text.startsWith(`${GlobalConfig.launcher.actionPrefix}animations `))
                        currentItem.clicked();
                    else
                        currentItem.modelData.onClicked(list.currentList);
                } else {
                    Apps.launch(currentItem.modelData);
                    root.screenState.launcher = false;
                }
            }
        }

        Keys.onUpPressed: list.currentList?.decrementCurrentIndex()
        Keys.onDownPressed: list.currentList?.incrementCurrentIndex()

        Keys.onEscapePressed: root.screenState.launcher = false

        Keys.onPressed: event => {
            if (!GlobalConfig.launcher.vimKeybinds)
                return;

            if (event.modifiers & Qt.ControlModifier) {
                if (event.key === Qt.Key_J || event.key === Qt.Key_N) {
                    list.currentList?.incrementCurrentIndex();
                    event.accepted = true;
                } else if (event.key === Qt.Key_K || event.key === Qt.Key_P) {
                    list.currentList?.decrementCurrentIndex();
                    event.accepted = true;
                }
            } else if (event.key === Qt.Key_Tab) {
                list.currentList?.incrementCurrentIndex();
                event.accepted = true;
            } else if (event.key === Qt.Key_Backtab || (event.key === Qt.Key_Tab && (event.modifiers & Qt.ShiftModifier))) {
                list.currentList?.decrementCurrentIndex();
                event.accepted = true;
            }
        }

        Component.onCompleted: {
            if (Visibilities.launcherInitialSearch) {
                text = Visibilities.launcherInitialSearch;
                Visibilities.launcherInitialSearch = "";
            }
            root.focusSearch();
        }

        Connections {
            function onLauncherChanged(): void {
                if (root.screenState?.launcher) {
                    if (Visibilities.launcherInitialSearch) {
                        search.text = Visibilities.launcherInitialSearch;
                        Visibilities.launcherInitialSearch = "";
                    }
                    root.focusSearch();
                    Qt.callLater(() => root.focusSearch());
                } else {
                    search.text = "";
                }
            }

            function onSessionChanged(): void {
                if (!root.screenState?.session)
                    root.focusSearch();
            }

            target: root.screenState
        }
    }

    Item {
        id: listWrapper

        implicitWidth: list.implicitWidth
        implicitHeight: list.implicitHeight + root.padding

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: search.top
        anchors.bottomMargin: root.padding

        ContentList {
            id: list

            content: root
            screenState: root.screenState
            panels: root.panels
            maxHeight: root.maxHeight - search.implicitHeight - root.padding * 3
            search: search
            padding: root.padding
            rounding: root.rounding
        }
    }
}
