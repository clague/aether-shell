pragma ComponentBehavior: Bound

import QtQuick
import Aether.Config
import qs.components
import qs.components.controls
import qs.services

Item {
    id: root

    property real parentWidth: 1920
    property real parentHeight: 1080

    readonly property bool isListening: VoiceTyping.isListening
    readonly property bool isPaused: VoiceTyping.isPaused
    readonly property color accentColor: isPaused ? Colours.palette.m3tertiary : Colours.palette.m3primary

    function updateFromSavedPosition(): void {
        if (dragArea.pressed)
            return;
        if (VoiceTyping.customPosition && VoiceTyping.pillX >= 0)
            root.x = Math.max(8, Math.min(parentWidth - root.width - 8, VoiceTyping.pillX));
        else
            root.x = Math.max(8, (parentWidth - root.width) / 2);
        if (VoiceTyping.customPosition && VoiceTyping.pillY >= 0)
            root.y = Math.max(8, Math.min(parentHeight - root.height - 8, VoiceTyping.pillY));
        else
            root.y = 16;
    }

    width: 320
    height: 48

    onParentWidthChanged: root.updateFromSavedPosition()
    onParentHeightChanged: root.updateFromSavedPosition()

    Component.onCompleted: root.updateFromSavedPosition()

    Connections {
        function onPillPositionChanged(): void {
            root.updateFromSavedPosition();
        }

        target: VoiceTyping
    }

    StyledRect {
        anchors.fill: parent
        radius: Tokens.rounding.full
        color: Colours.tPalette.m3surfaceContainerHigh
        border.width: 1
        border.color: Qt.alpha(Colours.palette.m3outlineVariant, 0.5)

        MouseArea {
            id: dragArea

            anchors.fill: parent
            cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
            drag.target: root
            drag.axis: Drag.XAndYAxis
            drag.minimumX: 8
            drag.minimumY: 8
            drag.maximumX: Math.max(8, root.parentWidth - root.width - 8)
            drag.maximumY: Math.max(8, root.parentHeight - root.height - 8)

            onClicked: VoiceTyping.togglePause()
            onReleased: {
                if (Math.abs(root.x - (VoiceTyping.customPosition ? VoiceTyping.pillX : (root.parentWidth - root.width) / 2)) > 4 || Math.abs(root.y - (VoiceTyping.customPosition ? VoiceTyping.pillY : 16)) > 4)
                    VoiceTyping.savePosition(root.x, root.y);
            }
        }

        Row {
            anchors.fill: parent
            anchors.leftMargin: Tokens.padding.medium
            anchors.rightMargin: Tokens.spacing.small
            spacing: Tokens.spacing.small

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                text: root.isPaused ? "pause" : "mic"
                color: root.accentColor
                fontStyle: Tokens.font.icon.medium
            }

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: 3

                Repeater {
                    model: 4

                    Rectangle {
                        id: waveBar

                        required property int index

                        readonly property real barLevel: (VoiceTyping.barLevels && VoiceTyping.barLevels.length > index) ? VoiceTyping.barLevels[index] : 0.0

                        width: 3
                        height: root.isListening ? Math.min(24, Math.max(4, 4 + barLevel * 20)) : 4
                        radius: 1.5
                        color: root.accentColor

                        anchors.verticalCenter: parent.verticalCenter

                        Behavior on height {
                            Anim {}
                        }
                    }
                }
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: 148
                text: VoiceTyping.statusText
                font: Tokens.font.label.medium
                elide: VoiceTyping.liveTranscript ? Text.ElideLeft : Text.ElideRight
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: root.isPaused ? "play_arrow" : "pause"
                type: IconButton.Text
                implicitWidth: 28
                implicitHeight: 28
                onClicked: VoiceTyping.togglePause()
            }

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                icon: "close"
                type: IconButton.Text
                implicitWidth: 28
                implicitHeight: 28
                onClicked: VoiceTyping.cancel()
            }
        }
    }
}
