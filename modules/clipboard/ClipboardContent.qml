pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.containers
import qs.components.controls
import qs.services
import qs.modules.launcher.services

Item {
    id: root

    readonly property alias cardOpacity: card.opacity
    readonly property int expandedImageHeight: Math.max(80, Math.min(240, ClipboardSettings.imageCardHeight || 116))
    readonly property string helperPath: `${Quickshell.shellDir}/modules/clipboard/clipboard-helper.py`

    property var initialItems: []
    property string initialTab: "clipboard"
    property string currentTab: initialTab
    property var allItems: []
    property var filteredItems: []
    property var filteredEmojis: []
    property var thumbMap: ({})
    property bool loading: false
    property real openedAt: 0

    signal closeRequested
    signal itemsUpdated(var items)

    function focusSearch(): void {
        const w = root.Window.window;
        if (w && !w.active && typeof w.requestActivate === "function")
            w.requestActivate();
        searchInput.forceActiveFocus();
    }

    function requestClose(): void {
        if (exitAnim.running)
            return;
        if (ClipboardSettings.autoClearSearch)
            searchInput.text = "";
        enterAnim.stop();
        exitAnim.start();
    }

    function refreshClipboard(): void {
        if (fetchProcess.running)
            return;
        loading = true;
        fetchProcess.command = ["python3", root.helperPath, "list", String(ClipboardSettings.maxHistory), ClipboardSettings.thumbDir];
        fetchProcess.running = true;
    }

    function refreshEmojis(): void {
        Emojis.reload();
        filteredEmojis = Emojis.search(searchInput.text.trim().toLowerCase()).slice(0, 1000);
        emojiList.currentIndex = 0;
        emojiList.positionViewAtBeginning();
    }

    function applyFilter(preservePosition = false): void {
        if (currentTab === "clipboard") {
            const prevIdx = list.currentIndex;
            const query = searchInput.text.trim().toLowerCase();
            if (query === "") {
                filteredItems = allItems;
            } else {
                filteredItems = allItems.filter(item => (item.title || "").toLowerCase().includes(query) || (item.details || "").toLowerCase().includes(query));
            }
            if (preservePosition && prevIdx >= 0 && prevIdx < filteredItems.length) {
                list.currentIndex = prevIdx;
            } else {
                list.currentIndex = 0;
                list.positionViewAtBeginning();
            }
        } else {
            refreshEmojis();
        }
    }

    function queueMissingThumbs(items: var): void {
        const missing = [];
        for (const item of items) {
            if (item.isImage && !item.thumb && !thumbMap[item.id])
                missing.push(String(item.id));
        }
        if (missing.length > 0 && !thumbProcess.running) {
            thumbProcess.command = ["python3", root.helperPath, "thumbs", ClipboardSettings.thumbDir, ...missing];
            thumbProcess.running = true;
        }
    }

    function copyItem(id: string): void {
        Quickshell.execDetached(["python3", root.helperPath, "copy", id]);
        if (ClipboardSettings.autoClearSearch)
            searchInput.text = "";
        root.requestClose();
    }

    function copyEmoji(glyph: string): void {
        Quickshell.execDetached(["wl-copy", glyph]);
        Emojis.recordUsage(glyph);
        if (ClipboardSettings.autoClearSearch)
            searchInput.text = "";
        root.requestClose();
    }

    function deleteItem(id: string): void {
        Quickshell.execDetached(["python3", root.helperPath, "delete", id, ClipboardSettings.thumbDir]);
        allItems = allItems.filter(item => item.id !== id);
        root.itemsUpdated(allItems);
        applyFilter(true);
    }

    function selectTab(tab: string): void {
        root.currentTab = tab;
        root.applyFilter();
        root.focusSearch();
    }

    onInitialTabChanged: {
        if (currentTab !== initialTab)
            currentTab = initialTab;
    }

    onCurrentTabChanged: {
        searchInput.text = "";
        if (currentTab === "clipboard")
            refreshClipboard();
        else
            refreshEmojis();
    }

    onVisibleChanged: {
        if (visible) {
            openedAt = Date.now();
            currentTab = initialTab;
            if (currentTab === "clipboard")
                refreshClipboard();
            else
                refreshEmojis();
            if (ClipboardSettings.autoFocusSearch)
                focusSearch();
        }
    }

    Component.onCompleted: {
        openedAt = Date.now();
        currentTab = initialTab;
        if (initialItems && initialItems.length > 0) {
            allItems = initialItems;
            filteredItems = initialItems;
        }
        if (currentTab === "clipboard")
            refreshClipboard();
        else if (filteredEmojis.length === 0)
            refreshEmojis();
        if (ClipboardSettings.autoFocusSearch)
            focusSearch();
    }

    Window.onActiveChanged: {
        if (Window.active && visible && ClipboardSettings.autoFocusSearch)
            root.focusSearch();
    }

    Connections {
        function onItemsChanged(): void {
            if (root.currentTab === "emojis")
                root.refreshEmojis();
        }

        target: Emojis
    }

    Connections {
        function onHistoryCleared(): void {
            root.allItems = [];
            root.filteredItems = [];
            root.refreshClipboard();
        }

        target: ClipboardSettings
    }

    Process {
        id: fetchProcess

        running: false

        stdout: StdioCollector {
            onStreamFinished: {
                root.loading = false;
                try {
                    const parsed = JSON.parse(text);
                    root.allItems = parsed;
                    root.itemsUpdated(parsed);
                    root.applyFilter();
                    root.queueMissingThumbs(parsed);
                } catch (e) {
                    console.error("Clipboard JSON parse error:", e);
                }
            }
        }
    }

    Process {
        id: thumbProcess

        running: false

        stdout: SplitParser {
            onRead: line => {
                try {
                    const entry = JSON.parse(line);
                    if (!entry || !entry.id || !entry.thumb)
                        return;
                    const next = Object.assign({}, root.thumbMap);
                    next[entry.id] = entry.thumb;
                    root.thumbMap = next;
                    for (const item of root.allItems) {
                        if (item.id === entry.id) {
                            item.thumb = entry.thumb;
                            break;
                        }
                    }
                    root.allItems = [...root.allItems];
                    root.applyFilter(true);
                } catch (e) {
                    // Ignore partial or malformed thumbnail lines.
                }
            }
        }
    }

    StyledRect {
        id: card

        anchors.centerIn: parent
        width: Math.min(850, parent.width - Tokens.padding.extraLarge * 2)
        height: Math.min(560, parent.height - Tokens.padding.extraLarge * 2)
        radius: Tokens.rounding.extraLarge
        color: Colours.palette.m3surface
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.35)

        transformOrigin: Item.Center
        scale: 0.96
        opacity: 0

        ParallelAnimation {
            id: enterAnim

            running: true

            Anim {
                target: card
                property: "scale"
                to: 1
            }
            Anim {
                target: card
                property: "opacity"
                to: 1
                type: Anim.DefaultEffects
            }
        }

        SequentialAnimation {
            id: exitAnim

            running: false

            ParallelAnimation {
                Anim {
                    target: card
                    property: "scale"
                    to: 0.96
                    type: Anim.FastSpatial
                }
                Anim {
                    target: card
                    property: "opacity"
                    to: 0
                    type: Anim.FastEffects
                }
            }

            ScriptAction {
                script: root.closeRequested()
            }
        }

        MouseArea {
            anchors.fill: parent

            onClicked: {}
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Tokens.padding.large
            spacing: Tokens.spacing.medium

            SearchBar {
                id: searchInput

                Layout.fillWidth: true
                placeholderText: root.currentTab === "clipboard" ? Tr.tr("Type to search clipboard...") : Tr.tr("Type to search emojis & symbols...")

                onTextChanged: root.applyFilter()
                onAccepted: {
                    if (Date.now() - root.openedAt < 400)
                        return;
                    if (root.currentTab === "clipboard")
                        list.copyCurrent();
                    else
                        emojiList.copyCurrent();
                }

                Keys.onUpPressed: {
                    if (root.currentTab === "clipboard")
                        list.decrementCurrentIndex();
                    else
                        emojiList.decrementCurrentIndex();
                }
                Keys.onDownPressed: {
                    if (root.currentTab === "clipboard")
                        list.incrementCurrentIndex();
                    else
                        emojiList.incrementCurrentIndex();
                }
                Keys.onDeletePressed: {
                    if (root.currentTab === "clipboard" && list.currentIndex >= 0 && list.currentIndex < root.filteredItems.length)
                        root.deleteItem(root.filteredItems[list.currentIndex].id);
                }
                Keys.onTabPressed: event => {
                    event.accepted = true;
                    root.selectTab(root.currentTab === "clipboard" ? "emojis" : "clipboard");
                }
                Keys.onEscapePressed: event => {
                    event.accepted = true;
                    if (Date.now() - root.openedAt < 400)
                        return;
                    if (searchInput.text !== "")
                        searchInput.text = "";
                    else
                        root.requestClose();
                }
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: Tokens.spacing.medium

                Item {
                    implicitWidth: historyTab.implicitWidth
                    implicitHeight: historyTab.implicitHeight

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectTab("clipboard")
                    }

                    StyledText {
                        id: historyTab

                        text: Tr.tr("History")
                        color: root.currentTab === "clipboard" ? Colours.palette.m3primary : Colours.palette.m3outline
                        font: Tokens.font.label.large
                    }
                }

                Item {
                    implicitWidth: emojiTab.implicitWidth
                    implicitHeight: emojiTab.implicitHeight

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.selectTab("emojis")
                    }

                    StyledText {
                        id: emojiTab

                        text: Tr.tr("Emojis")
                        color: root.currentTab === "emojis" ? Colours.palette.m3primary : Colours.palette.m3outline
                        font: Tokens.font.label.large
                    }
                }

                Item {
                    Layout.fillWidth: true
                }

                StyledText {
                    text: root.currentTab === "clipboard" ? (root.allItems.length > 0 ? `${root.filteredItems.length}/${root.allItems.length}` : "") : `${root.filteredEmojis.length}`
                    color: Colours.palette.m3outline
                    font: Tokens.font.label.medium
                }
            }

            StyledRect {
                Layout.fillWidth: true
                implicitHeight: 1
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.25)
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                StyledListView {
                    id: list

                    function copyCurrent(): void {
                        if (currentIndex >= 0 && currentIndex < root.filteredItems.length)
                            root.copyItem(root.filteredItems[currentIndex].id);
                    }

                    anchors.fill: parent
                    visible: root.currentTab === "clipboard"
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    preferredHighlightBegin: 0
                    preferredHighlightEnd: height
                    highlightRangeMode: ListView.ApplyRange
                    keyNavigationWraps: false
                    model: root.filteredItems

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: list
                    }

                    delegate: Item {
                        id: itemDelegate

                        required property var modelData
                        required property int index

                        readonly property bool selected: list.currentIndex === index
                        readonly property bool isImage: modelData.isImage
                        readonly property int thumbHeight: Math.max(64, root.expandedImageHeight - 16)
                        readonly property string thumbPath: modelData.thumb || root.thumbMap[modelData.id] || ""

                        width: list.width
                        height: isImage && selected ? root.expandedImageHeight : 46

                        HoverHandler {
                            id: itemHover
                        }

                        StyledRect {
                            anchors.fill: parent
                            radius: Tokens.rounding.small
                            color: itemDelegate.selected ? Qt.alpha(Colours.palette.m3primary, 0.16) : itemHover.hovered ? Qt.alpha(Colours.palette.m3onSurface, 0.06) : "transparent"

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    list.currentIndex = itemDelegate.index;
                                    if (!itemDelegate.isImage || itemDelegate.selected)
                                        root.copyItem(itemDelegate.modelData.id);
                                }
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.padding.medium
                                anchors.rightMargin: Tokens.padding.medium
                                spacing: Tokens.spacing.medium

                                StyledRect {
                                    visible: itemDelegate.isImage
                                    implicitWidth: itemDelegate.selected ? Math.min(280, Math.round(itemDelegate.thumbHeight * 1.45)) : 32
                                    implicitHeight: itemDelegate.selected ? itemDelegate.thumbHeight : 32
                                    radius: Tokens.rounding.extraSmall
                                    color: Colours.palette.m3surfaceContainerHighest
                                    clip: true

                                    Image {
                                        anchors.fill: parent
                                        anchors.margins: itemDelegate.selected ? 4 : 0
                                        source: (itemDelegate.thumbPath && width > 0 && height > 0) ? `file://${itemDelegate.thumbPath}` : ""
                                        sourceSize: {
                                            const dpr = (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1;
                                            return Qt.size(Math.max(1, Math.round(width * dpr)), Math.max(1, Math.round(height * dpr)));
                                        }
                                        fillMode: itemDelegate.selected ? Image.PreserveAspectFit : Image.PreserveAspectCrop
                                        asynchronous: true
                                        cache: false
                                    }
                                }

                                MaterialIcon {
                                    visible: !itemDelegate.isImage
                                    text: itemDelegate.modelData.type === "url" ? "link" : itemDelegate.modelData.type === "code" ? "terminal" : "notes"
                                    color: itemDelegate.selected ? Colours.palette.m3primary : Colours.palette.m3outline
                                    fontStyle: Tokens.font.icon.small
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: itemDelegate.modelData.title
                                        color: itemDelegate.selected ? Colours.palette.m3primary : Colours.palette.m3onSurface
                                        font: Tokens.font.body.medium
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }

                                    StyledText {
                                        Layout.fillWidth: true
                                        visible: itemDelegate.modelData.details.length > 0
                                        text: itemDelegate.modelData.details
                                        color: Colours.palette.m3outline
                                        font: Tokens.font.label.small
                                        elide: Text.ElideRight
                                        maximumLineCount: 1
                                    }
                                }

                                IconButton {
                                    visible: itemDelegate.selected || itemHover.hovered
                                    icon: "content_copy"
                                    type: IconButton.Text
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    onClicked: root.copyItem(itemDelegate.modelData.id)
                                }

                                IconButton {
                                    visible: itemDelegate.selected || itemHover.hovered
                                    icon: "delete"
                                    type: IconButton.Text
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    onClicked: root.deleteItem(itemDelegate.modelData.id)
                                }
                            }
                        }
                    }
                }

                StyledText {
                    anchors.centerIn: parent
                    visible: root.currentTab === "clipboard" && !root.loading && root.filteredItems.length === 0
                    text: searchInput.text.length > 0 ? Tr.tr("No matching entries") : Tr.tr("No clipboard history")
                    color: Colours.palette.m3outline
                    font: Tokens.font.body.medium
                }

                StyledListView {
                    id: emojiList

                    function copyCurrent(): void {
                        if (currentIndex >= 0 && currentIndex < root.filteredEmojis.length)
                            root.copyEmoji(root.filteredEmojis[currentIndex].char);
                    }

                    anchors.fill: parent
                    visible: root.currentTab === "emojis"
                    clip: true
                    spacing: 2
                    boundsBehavior: Flickable.StopAtBounds
                    preferredHighlightBegin: 0
                    preferredHighlightEnd: height
                    highlightRangeMode: ListView.ApplyRange
                    keyNavigationWraps: false
                    model: root.filteredEmojis

                    StyledScrollBar.vertical: StyledScrollBar {
                        flickable: emojiList
                    }

                    delegate: Item {
                        id: emojiDelegate

                        required property var modelData
                        required property int index

                        readonly property bool selected: emojiList.currentIndex === index

                        width: emojiList.width
                        height: 42

                        HoverHandler {
                            id: emojiHover
                        }

                        StyledRect {
                            anchors.fill: parent
                            radius: Tokens.rounding.small
                            color: emojiDelegate.selected ? Qt.alpha(Colours.palette.m3primary, 0.16) : emojiHover.hovered ? Qt.alpha(Colours.palette.m3onSurface, 0.06) : "transparent"

                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.copyEmoji(emojiDelegate.modelData.char)
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Tokens.padding.medium
                                anchors.rightMargin: Tokens.padding.medium
                                spacing: Tokens.spacing.medium

                                Item {
                                    implicitWidth: Math.max(34, glyphText.implicitWidth + 8)
                                    implicitHeight: 32

                                    Text {
                                        id: glyphText

                                        anchors.centerIn: parent
                                        text: emojiDelegate.modelData.char || ""
                                        color: Colours.palette.m3onSurface
                                        font.pixelSize: 20
                                    }
                                }

                                StyledText {
                                    Layout.fillWidth: true
                                    text: emojiDelegate.modelData.name || ""
                                    color: emojiDelegate.selected ? Colours.palette.m3primary : Colours.palette.m3onSurface
                                    font: Tokens.font.body.medium
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                }

                                IconButton {
                                    visible: emojiDelegate.selected || emojiHover.hovered
                                    icon: "content_copy"
                                    type: IconButton.Text
                                    implicitWidth: 28
                                    implicitHeight: 28
                                    onClicked: root.copyEmoji(emojiDelegate.modelData.char)
                                }
                            }
                        }
                    }
                }

                StyledText {
                    anchors.centerIn: parent
                    visible: root.currentTab === "emojis" && root.filteredEmojis.length === 0
                    text: Tr.tr("No matching emojis")
                    color: Colours.palette.m3outline
                    font: Tokens.font.body.medium
                }
            }

            StyledRect {
                visible: ClipboardSettings.showInstructions
                Layout.fillWidth: true
                implicitHeight: 1
                color: Qt.alpha(Colours.palette.m3outlineVariant, 0.25)
            }

            StyledText {
                visible: ClipboardSettings.showInstructions
                Layout.fillWidth: true
                text: root.currentTab === "clipboard" ? Tr.tr("↑↓ Navigate  •  Enter Copy  •  Del Delete  •  Tab Emojis  •  Esc Close") : Tr.tr("↑↓ Navigate  •  Enter Copy  •  Tab History  •  Esc Close")
                color: Colours.palette.m3outline
                font: Tokens.font.label.small
                elide: Text.ElideRight
            }
        }
    }
}
