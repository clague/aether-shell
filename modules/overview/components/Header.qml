pragma ComponentBehavior: Bound

import QtQuick
import Aether.Config
import Aether.I18n
import qs.components
import qs.services

Item {
    id: root

    signal closeRequested

    implicitWidth: parent.width
    implicitHeight: segmentedNav.implicitHeight + Tokens.padding.large * 2

    // Centered Segmented Navigation Tabs
    SegmentedNav {
        id: segmentedNav

        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: Tokens.padding.large
    }

    // Top Right Close Pill Button
    StyledRect {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: Tokens.padding.large
        implicitWidth: closeRow.implicitWidth + Tokens.padding.medium * 2
        implicitHeight: 32
        radius: Tokens.rounding.full
        color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 0)
        border.width: 1
        border.color: Colours.palette.m3outlineVariant

        Row {
            id: closeRow

            anchors.centerIn: parent
            spacing: Tokens.spacing.small

            StyledRect {
                id: escKey

                implicitWidth: escText.implicitWidth + Tokens.padding.small
                implicitHeight: escText.implicitHeight + Tokens.padding.extraSmall
                radius: Tokens.rounding.small
                color: Colours.palette.m3surfaceContainerHighest

                StyledText {
                    id: escText

                    anchors.centerIn: parent
                    text: Tr.tr("Esc")
                    font: Tokens.font.label.builders.medium.weight(Font.Bold).build()
                    color: Colours.palette.m3onSurfaceVariant
                }
            }

            StyledText {
                text: Tr.tr("Close")
                font: Tokens.font.label.large
                color: Colours.palette.m3onSurface
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        StateLayer {
            anchors.fill: parent
            radius: Tokens.rounding.full
            onClicked: root.closeRequested()
        }
    }
}
