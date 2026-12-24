import QtQuick
import QtQuick.Layouts
import Aether
import Aether.Config
import Aether.I18n
import qs.components
import qs.services
import qs.services.cold.weather

ColumnLayout {
    id: root

    spacing: Tokens.spacing.medium

    StyledText {
        Layout.leftMargin: Tokens.padding.medium
        visible: forecastRepeater.count > 0
        text: Tr.tr("7-Day Forecast")
        font: AppFonts.pinned(Tokens.font.body.builders.medium, "body", "medium").weight(Font.DemiBold).build()
        color: Colours.palette.m3onSurface
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Tokens.spacing.small

        Repeater {
            id: forecastRepeater

            model: CUtils.clamp(Math.floor((root.width + parent.spacing) / (Tokens.sizes.lock.forecastItemWidth + parent.spacing)), 0, Weather.forecast.length)

            StyledRect {
                id: forecastItem

                required property int index
                readonly property var modelData: Weather.forecast[index]

                Layout.fillWidth: true
                implicitHeight: forecastItemColumn.implicitHeight + Tokens.padding.medium * 2

                radius: Tokens.rounding.large
                color: Colours.layer(Colours.palette.m3surfaceContainerHigh, 2)

                ColumnLayout {
                    id: forecastItemColumn

                    anchors.centerIn: parent
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: forecastItem.index === 0 ? Tr.tr("Today") : new Date(forecastItem.modelData.date).toLocaleDateString(Qt.locale(), "ddd")
                        font: AppFonts.pinned(Tokens.font.body.builders.medium, "body", "medium").weight(Font.DemiBold).build()
                        color: Colours.palette.m3primary
                    }

                    StyledText {
                        Layout.topMargin: -Tokens.spacing.extraSmall
                        Layout.alignment: Qt.AlignHCenter
                        text: new Date(forecastItem.modelData.date).toLocaleDateString(Qt.locale(), "MMM d")
                        font: AppFonts.pinned(Tokens.font.body.builders.small, "body", "small").build()
                        opacity: 0.7
                        color: Colours.palette.m3onSurfaceVariant
                    }

                    MaterialIcon {
                        Layout.alignment: Qt.AlignHCenter
                        text: forecastItem.modelData.icon
                        fontStyle: Tokens.font.icon.extraLarge
                        color: Colours.palette.m3secondary
                    }

                    StyledText {
                        Layout.alignment: Qt.AlignHCenter
                        text: {
                            const min = Weather.formatTemp(forecastItem.modelData.minTempC).slice(0, -1);
                            const max = Weather.formatTemp(forecastItem.modelData.maxTempC).slice(0, -1);
                            return `${min} / ${max}`;
                        }
                        font: AppFonts.pinned(Tokens.font.body.builders.small, "body", "small").weight(Font.DemiBold).build()
                        color: Colours.palette.m3onSurface
                    }
                }
            }
        }
    }
}
