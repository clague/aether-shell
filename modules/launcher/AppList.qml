pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.items
import qs.modules.launcher.services

StyledListView {
    id: root

    required property SearchBar search
    required property ScreenState screenState

    property string displayText
    property bool _ready: false

    readonly property string requestedState: stateForText(search.text)
    readonly property string displayState: stateForText(displayText)
    readonly property string effectiveText: root._ready ? root.displayText : root.search.text
    readonly property bool usesPlainModel: root.stateForText(root.effectiveText) === "emoji"
    readonly property var emojiResults: root.usesPlainModel ? root.resultsForText(root.effectiveText) : []
    property var emojiModelIds: []

    // Emoji search can replace most of the list at once; ScriptModel's diff is quadratic for
    // that. Keep a ListModel and apply removals/moves so ListView's transitions still run.
    property ScriptModel listModel: ScriptModel {
        values: root.usesPlainModel ? [] : root.resultsForText(root.effectiveText)
        onValuesChanged: root.currentIndex = 0
    }

    property ListModel emojiModel: ListModel {}

    function syncDisplayText(): void {
        if (screenState.launcher && requestedState === displayState)
            displayText = search.text;
    }

    function ensureStateLoaded(): void {
        if (state === "scheme" || state === "variant")
            Schemes.reload();
        if (state === "emoji")
            Emojis.reload();
        if (state === "clipboard")
            Clipboard.reload();
        if (state !== "scheme" && state !== "variant")
            Colours.showPreview = false;
    }

    function openAiPrompt(prompt: string): void {
        const available = GlobalConfig.ai.enableOllama !== false || GlobalConfig.ai.enableOpenRouter === true || GlobalConfig.ai.enableOpenClaw === true || GlobalConfig.ai.enableCustom === true;
        if (!available) {
            Toaster.toast(Tr.tr("AI assistant unavailable"), Tr.tr("Enable an AI provider in Nexus first"), "smart_toy");
            return;
        }
        root.screenState.launcher = false;
        Visibilities.initialSidebarTab = "ai";
        Visibilities.initialAiPrompt = prompt;
        Visibilities.requestAiNewChat = true;
        root.screenState.sidebar = true;
    }

    function stateForText(text: string): string {
        const calcPrefix = GlobalConfig.launcher.calcPrefix;
        if (calcPrefix && text.startsWith(calcPrefix))
            return "calc";

        const aiPrefix = GlobalConfig.launcher.aiPrefix;
        if (aiPrefix && text.startsWith(aiPrefix))
            return "aiPrompt";

        const prefix = GlobalConfig.launcher.actionPrefix;
        if (text.startsWith(prefix)) {
            const actionPrefixes = GlobalConfig.aether.variants.clipboard === AetherVariant.Op ? ["calc", "scheme", "variant", "emoji", "windows", "theme"] : ["calc", "scheme", "variant", "emoji", "clipboard", "windows", "theme"];
            for (const action of actionPrefixes)
                if (text.startsWith(`${prefix}${action} `))
                    return action;

            return "actions";
        }

        return "apps";
    }

    function syncEmojiModel(): void {
        const target = root.emojiResults || [];
        const oldIds = root.emojiModelIds;
        if (!oldIds.length || target.length > 300) {
            root.emojiModel.clear();
            if (target.length)
                root.emojiModel.append(target.map(item => ({
                            modelData: item
                        })));
            root.emojiModelIds = target.map(item => item.id);
            return;
        }

        const wanted = new Set(target.map(item => item.id));
        for (let i = oldIds.length - 1; i >= 0; ) {
            if (!wanted.has(oldIds[i])) {
                let end = i;
                while (i >= 0 && !wanted.has(oldIds[i]))
                    i--;
                const start = i + 1;
                root.emojiModel.remove(start, end - start + 1);
                oldIds.splice(start, end - start + 1);
            } else {
                i--;
            }
        }

        const pos = new Map();
        for (let i = 0; i < oldIds.length; i++)
            pos.set(oldIds[i], i);
        for (let k = 0; k < target.length; k++) {
            const id = target[k].id;
            if (k < oldIds.length && oldIds[k] === id)
                continue;
            const j = pos.get(id);
            if (j !== undefined) {
                root.emojiModel.move(j, k, 1);
                oldIds.splice(j, 1);
                oldIds.splice(k, 0, id);
                const from = Math.min(j, k);
                const to = Math.max(j, k);
                for (let z = from; z <= to; z++)
                    pos.set(oldIds[z], z);
            } else {
                root.emojiModel.insert(k, {
                    modelData: target[k]
                });
                oldIds.splice(k, 0, id);
                for (let z = k; z < oldIds.length; z++)
                    pos.set(oldIds[z], z);
            }
        }
        root.emojiModelIds = oldIds;
    }

    function resultsForText(text: string): var {
        switch (stateForText(text)) {
        case "actions":
            return Actions.query(text);
        case "calc":
            return [0];
        case "aiPrompt":
            return [0];
        case "scheme":
            return Schemes.query(text);
        case "variant":
            return M3Variants.query(text);
        case "theme":
            return ThemeManager.query(text);
        case "emoji":
            {
                const prefix = GlobalConfig.launcher.actionPrefix;
                const queryText = text.slice((prefix + "emoji ").length).toLowerCase();
                return Emojis.search(queryText);
            }
        case "clipboard":
            {
                const prefix = GlobalConfig.launcher.actionPrefix;
                const queryText = text.slice((prefix + "clipboard ").length).toLowerCase();
                if (!queryText)
                    return Clipboard.getSortedItems();
                return Clipboard.items.filter(function (item) {
                    return item.preview.toLowerCase().includes(queryText);
                });
            }
        case "windows":
            return Windows.items;
        default:
            return Apps.search(text);
        }
    }

    model: root.usesPlainModel ? root.emojiModel : root.listModel
    onModelChanged: root.currentIndex = 0

    onEmojiResultsChanged: {
        root.currentIndex = 0;
        if (root.usesPlainModel)
            root.syncEmojiModel();
    }

    spacing: Tokens.spacing.small
    orientation: Qt.Vertical
    implicitHeight: Math.max(0, (Tokens.sizes.launcher.itemHeight + spacing) * Math.min(Config.launcher.maxShown, count) - spacing)

    preferredHighlightBegin: 0
    preferredHighlightEnd: height
    highlightRangeMode: ListView.ApplyRange

    highlightFollowsCurrentItem: false

    highlight: StyledRect {
        radius: Tokens.rounding.large
        color: Colours.palette.m3onSurface
        opacity: 0.08

        y: root.currentItem?.y ?? 0
        implicitWidth: root.width
        implicitHeight: root.currentItem?.implicitHeight ?? 0

        Behavior on y {
            Anim {}
        }
    }

    state: screenState.launcher ? requestedState : displayState

    onStateChanged: root.ensureStateLoaded()

    onCurrentItemChanged: {
        if (state === "scheme" || state === "variant") {
            if (currentItem && currentItem.modelData) // qmllint disable missing-property
                previewTimer.restart();
        }
    }

    Component.onDestruction: {
        Colours.showPreview = false;
    }

    Component.onCompleted: {
        displayText = search.text;
        root._ready = true;
        root.ensureStateLoaded();
        if (root.usesPlainModel)
            root.syncEmojiModel();
    }

    states: [
        State {
            name: "apps"

            PropertyChanges {
                root.delegate: appItem
            }
        },
        State {
            name: "actions"

            PropertyChanges {
                root.delegate: actionItem
            }
        },
        State {
            name: "calc"

            PropertyChanges {
                root.delegate: calcItem
            }
        },
        State {
            name: "aiPrompt"

            PropertyChanges {
                root.delegate: aiPromptItem
            }
        },
        State {
            name: "scheme"

            PropertyChanges {
                root.delegate: schemeItem
            }
        },
        State {
            name: "variant"

            PropertyChanges {
                root.delegate: variantItem
            }
        },
        State {
            name: "theme"

            PropertyChanges {
                root.delegate: themeItem
            }
        },
        State {
            name: "emoji"

            PropertyChanges {
                root.delegate: emojiItem
            }
        },
        State {
            name: "clipboard"

            PropertyChanges {
                root.delegate: clipItem
            }
        },
        State {
            name: "windows"

            PropertyChanges {
                root.delegate: windowsItem
            }
        }
    ]

    transitions: Transition {
        SequentialAnimation {
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 1
                    to: 0
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 1
                    to: 0.9
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardAccel
                }
            }
            PropertyAction {
                target: root
                property: "delegate"
                value: null
            }
            ScriptAction {
                script: root.displayText = root.search.text
            }
            PropertyAction {
                target: root
                property: "delegate"
            }
            ParallelAnimation {
                Anim {
                    target: root
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
                Anim {
                    target: root
                    property: "scale"
                    from: 0.9
                    to: 1
                    duration: Tokens.anim.durations.small
                    easing: Tokens.anim.standardDecel
                }
            }
            PropertyAction {
                target: root.add
                property: "enabled"
                value: !root.usesPlainModel
            }
            PropertyAction {
                target: root.remove
                property: "enabled"
                value: !root.usesPlainModel
            }
        }
    }

    StyledScrollBar.vertical: StyledScrollBar {
        flickable: root
    }

    add: Transition {
        enabled: !root.state && !root.usesPlainModel

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 0
            to: 1
        }
    }

    remove: Transition {
        enabled: !root.state && !root.usesPlainModel

        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            from: 1
            to: 0
        }
    }

    move: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    addDisplaced: Transition {
        enabled: !root.usesPlainModel

        Anim {
            property: "y"
            type: Anim.StandardSmall
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    displaced: Transition {
        Anim {
            property: "y"
        }
        Anim {
            type: Anim.DefaultEffects
            property: "opacity"
            to: 1
        }
    }

    Timer {
        id: previewTimer

        interval: 100
        onTriggered: {
            if (!root.currentItem || !root.currentItem.modelData) // qmllint disable missing-property
                return;
            if (root.state === "scheme") {
                const schemeData = root.currentItem.modelData; // qmllint disable missing-property
                Colours.load(JSON.stringify({
                    name: schemeData.name,
                    flavour: schemeData.flavour,
                    variant: Colours.variant,
                    mode: Colours.light ? "light" : "dark",
                    colours: schemeData.colours
                }), true);
                Colours.showPreview = true;
            } else if (root.state === "variant") {
                const variantData = root.currentItem.modelData; // qmllint disable missing-property
                M3Variants.previewVariant(variantData.variant);
            }
        }
    }

    Component {
        id: appItem

        AppItem {
            screenState: root.screenState
        }
    }

    Component {
        id: actionItem

        ActionItem {
            list: root
        }
    }

    Component {
        id: calcItem

        Loader {
            function onClicked(): void {
                if (item && typeof item.onClicked === "function") // qmllint disable missing-property
                    item.onClicked(); // qmllint disable missing-property
            }

            width: root.width
            height: (item as Item)?.implicitHeight ?? Tokens.sizes.launcher.itemHeight
            Component.onCompleted: setSource(Qt.resolvedUrl("items/CalcItem.qml"), {
                list: root
            })
        }
    }

    Component {
        id: aiPromptItem

        AiPromptItem {
            list: root
        }
    }

    Component {
        id: schemeItem

        SchemeItem {
            list: root
        }
    }

    Component {
        id: themeItem

        ThemeItem {
            list: root
        }
    }

    Component {
        id: variantItem

        VariantItem {
            list: root
        }
    }

    Component {
        id: emojiItem

        EmojiItem {
            list: root
        }
    }

    Component {
        id: clipItem

        ClipItem {
            list: root
        }
    }

    Component {
        id: windowsItem

        WindowSwitcherItem {
            list: root
        }
    }

    Connections {
        function onTextChanged() {
            root.syncDisplayText();
        }

        target: root.search
    }

    Connections {
        function onLauncherChanged() {
            root.syncDisplayText();
        }

        target: root.screenState
    }
}
