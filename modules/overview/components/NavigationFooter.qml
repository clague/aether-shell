pragma ComponentBehavior: Bound

import QtQuick
import Aether.Config
import Aether.I18n
import qs.components
import qs.services

Item {
    id: root

    implicitWidth: parent.width
    implicitHeight: 48

    Row {
        anchors.centerIn: parent
        spacing: Tokens.spacing.large

        // 1. Navigate
        Row {
            spacing: Tokens.spacing.small
            anchors.verticalCenter: parent.verticalCenter

            MaterialIcon {
                text: "open_with"
                fontStyle: Tokens.font.icon.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                text: Tr.tr("Navigate")
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // 2. Enter: Switch
        Row {
            spacing: Tokens.spacing.extraSmall
            anchors.verticalCenter: parent.verticalCenter

            StyledRect {
                implicitWidth: enterText.implicitWidth + 14
                implicitHeight: Math.max(22, enterText.implicitHeight + 4)
                radius: Tokens.rounding.small
                color: Colours.palette.m3surfaceContainerHigh
                border.width: 1
                border.color: Colours.palette.m3outlineVariant

                StyledText {
                    id: enterText

                    anchors.centerIn: parent
                    text: Tr.tr("Enter")
                    font: Tokens.font.label.builders.medium.weight(Font.Bold).build()
                    color: Colours.palette.m3primary
                }
            }

            StyledText {
                text: Tr.tr("Switch to Workspace")
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // 3. Middle Drag Move
        Row {
            spacing: Tokens.spacing.extraSmall
            anchors.verticalCenter: parent.verticalCenter

            StyledRect {
                implicitWidth: dragKeyText.implicitWidth + 14
                implicitHeight: Math.max(22, dragKeyText.implicitHeight + 4)
                radius: Tokens.rounding.small
                color: Colours.palette.m3surfaceContainerHigh
                border.width: 1
                border.color: Colours.palette.m3outlineVariant

                StyledText {
                    id: dragKeyText

                    anchors.centerIn: parent
                    text: Tr.tr("Middle Drag")
                    font: Tokens.font.label.builders.medium.weight(Font.Bold).build()
                    color: Colours.palette.m3primary
                }
            }

            StyledText {
                text: Tr.tr("Move Window")
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // 4. Middle Click: Close
        Row {
            spacing: Tokens.spacing.extraSmall
            anchors.verticalCenter: parent.verticalCenter

            StyledRect {
                implicitWidth: midKeyText.implicitWidth + 14
                implicitHeight: Math.max(22, midKeyText.implicitHeight + 4)
                radius: Tokens.rounding.small
                color: Colours.palette.m3surfaceContainerHigh
                border.width: 1
                border.color: Colours.palette.m3outlineVariant

                StyledText {
                    id: midKeyText

                    anchors.centerIn: parent
                    text: Tr.tr("Middle Click")
                    font: Tokens.font.label.builders.medium.weight(Font.Bold).build()
                    color: Colours.palette.m3primary
                }
            }

            StyledText {
                text: Tr.tr("Close Window")
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        // 5. 4-Finger Touchpad Gesture
        Row {
            spacing: Tokens.spacing.small
            anchors.verticalCenter: parent.verticalCenter

            MaterialIcon {
                text: "touch_app"
                fontStyle: Tokens.font.icon.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                text: Tr.tr("4-Finger Swipe Gesture")
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurfaceVariant
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }
}
