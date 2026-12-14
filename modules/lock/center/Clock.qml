pragma ComponentBehavior: Bound

import QtQuick
import Aether.Config
import Aether.I18n
import qs.components
import qs.services

// The lock clock: hours, minutes and, in 12-hour mode, a small AM/PM. Sized from the headline
// token like the desktop clock, so both follow the interface scale. It used to be the headline
// font at seven times its size and a 30% width axis -- around 224 pt on a 1440p screen, and so
// condensed that the digits were hard to read.
Item {
    id: root

    required property real centerScale

    readonly property real size: Tokens.font.headline.large.pointSize * 3 * root.centerScale
    readonly property var font: Tokens.font.clock.size(root.size)

    implicitWidth: row.implicitWidth
    implicitHeight: row.implicitHeight

    Row {
        id: row

        spacing: Tokens.spacing.small * root.centerScale

        StyledText {
            text: Time.hourStr
            color: Colours.palette.m3primary
            font: root.font.weight(Font.DemiBold).build()
        }

        StyledText {
            text: ":"
            color: Colours.palette.m3tertiary
            opacity: 0.85
            font: root.font.build()
        }

        StyledText {
            id: minutes

            text: Time.minuteStr
            color: Colours.palette.m3secondary
            font: root.font.weight(Font.DemiBold).build()
        }

        Item {
            // Row positions its children itself, so the badge is bottom-aligned inside a box
            // as tall as the digits rather than by anchoring to the Row.
            implicitWidth: amPm.implicitWidth
            implicitHeight: minutes.implicitHeight
            visible: Units.twelveHourClock

            StyledText {
                id: amPm

                anchors.bottom: parent.bottom
                anchors.bottomMargin: root.size * 0.12
                text: Time.amPmStr
                color: Colours.palette.m3onSurfaceVariant
                font: Tokens.font.clock.size(root.size * 0.3).weight(Font.Medium).build()
            }
        }
    }
}
