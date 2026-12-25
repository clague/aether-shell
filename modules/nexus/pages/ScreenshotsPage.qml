pragma ComponentBehavior: Bound

import "../../sidebar/aiendpoints.js" as AiEndpoints
import QtQuick
import QtQuick.Layouts
import Aether.Config
import Aether.I18n
import qs.components
import qs.components.controls
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    readonly property bool custom: !GlobalConfig.aether.windowFrame.followWm
    readonly property list<string> ocrValues: ["local", "vision", "ocrspace"]
    readonly property list<MenuItem> ocrItems: [
        MenuItem {
            text: Tr.tr("Local (tesseract)")
        },
        MenuItem {
            text: Tr.tr("Vision model")
        },
        MenuItem {
            text: Tr.tr("OCR.space")
        }
    ]
    readonly property string ocrService: GlobalConfig.aether.screenshotEditor.ocrProvider
    readonly property string ocrEndpointHint: root.ocrService === "ocrspace" ? "https://api.ocr.space/parse/image" : root.ocrService === "vision" ? Tr.tr("active AI provider") : ""
    readonly property list<string> providerValues: ["google", "deepl", "libretranslate"]
    readonly property list<MenuItem> providerItems: [
        MenuItem {
            text: Tr.tr("Google")
        },
        MenuItem {
            text: Tr.tr("DeepL")
        },
        MenuItem {
            text: Tr.tr("LibreTranslate")
        }
    ]
    readonly property string provider: GlobalConfig.aether.screenshotEditor.translateProvider
    readonly property string endpointHint: root.provider === "deepl" ? "https://api-free.deepl.com/v2/translate" : root.provider === "libretranslate" ? "https://libretranslate.com/translate" : "https://translate.googleapis.com/translate_a/single"

    title: Tr.tr("Screenshots")

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Window frame")
        }

        ToggleRow {
            first: true
            last: true
            text: Tr.tr("Follow the window manager")
            subtext: Tr.tr("Use Hyprland's rounding, border and shadow values")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "followWm"
            checked: GlobalConfig.aether.windowFrame.followWm
            onToggled: GlobalConfig.aether.windowFrame.followWm = checked
        }

        SectionHeader {
            visible: root.custom
            text: Tr.tr("Custom frame")
        }

        StepperRow {
            visible: root.custom
            first: true
            label: Tr.tr("Rounding")
            subtext: Tr.tr("Corner radius in pixels")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "rounding"
            value: GlobalConfig.aether.windowFrame.rounding
            from: 0
            to: 40
            stepSize: 1
            onMoved: v => GlobalConfig.aether.windowFrame.rounding = v
        }

        StepperRow {
            visible: root.custom
            label: Tr.tr("Border width")
            subtext: Tr.tr("Border width in pixels; 0 disables it")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "borderSize"
            value: GlobalConfig.aether.windowFrame.borderSize
            from: 0
            to: 20
            stepSize: 1
            onMoved: v => GlobalConfig.aether.windowFrame.borderSize = v
        }

        TextFieldRow {
            visible: root.custom
            last: !GlobalConfig.aether.windowFrame.shadowEnabled
            label: Tr.tr("Border colour")
            subtext: Tr.tr("Hex or rgba() colour")
            value: GlobalConfig.aether.windowFrame.borderColor
            placeholderText: "rgba(0, 0, 0, 0.22)"
            onEditingFinished: value => {
                GlobalConfig.aether.windowFrame.borderColor = value;
            }
        }

        ToggleRow {
            visible: root.custom
            text: Tr.tr("Shadow")
            subtext: Tr.tr("Draw a soft shadow behind the window")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "shadowEnabled"
            checked: GlobalConfig.aether.windowFrame.shadowEnabled
            onToggled: GlobalConfig.aether.windowFrame.shadowEnabled = checked
        }

        StepperRow {
            visible: root.custom && GlobalConfig.aether.windowFrame.shadowEnabled
            label: Tr.tr("Shadow range")
            subtext: Tr.tr("Shadow blur range in pixels")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "shadowRange"
            value: GlobalConfig.aether.windowFrame.shadowRange
            from: 0
            to: 100
            stepSize: 1
            onMoved: v => GlobalConfig.aether.windowFrame.shadowRange = v
        }

        StepperRow {
            visible: root.custom && GlobalConfig.aether.windowFrame.shadowEnabled
            label: Tr.tr("Shadow power")
            subtext: Tr.tr("Hyprland's render power, 1 (soft) to 4 (crisp)")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "shadowPower"
            value: GlobalConfig.aether.windowFrame.shadowPower
            from: 1
            to: 4
            stepSize: 1
            onMoved: v => GlobalConfig.aether.windowFrame.shadowPower = v
        }

        StepperRow {
            visible: root.custom && GlobalConfig.aether.windowFrame.shadowEnabled
            label: Tr.tr("Horizontal offset")
            subtext: Tr.tr("Shadow offset in pixels")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "shadowOffsetX"
            value: GlobalConfig.aether.windowFrame.shadowOffsetX
            from: -50
            to: 50
            stepSize: 1
            onMoved: v => GlobalConfig.aether.windowFrame.shadowOffsetX = v
        }

        StepperRow {
            visible: root.custom && GlobalConfig.aether.windowFrame.shadowEnabled
            label: Tr.tr("Vertical offset")
            subtext: Tr.tr("Shadow offset in pixels")
            configNode: GlobalConfig.aether.windowFrame
            propertyName: "shadowOffsetY"
            value: GlobalConfig.aether.windowFrame.shadowOffsetY
            from: -50
            to: 50
            stepSize: 1
            onMoved: v => GlobalConfig.aether.windowFrame.shadowOffsetY = v
        }

        TextFieldRow {
            visible: root.custom && GlobalConfig.aether.windowFrame.shadowEnabled
            last: true
            label: Tr.tr("Shadow colour")
            subtext: Tr.tr("Hex or rgba() colour")
            value: GlobalConfig.aether.windowFrame.shadowColor
            placeholderText: "rgba(0, 0, 0, 0.35)"
            onEditingFinished: value => {
                GlobalConfig.aether.windowFrame.shadowColor = value;
            }
        }

        SectionHeader {
            text: Tr.tr("Text recognition and translation")
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: Tokens.padding.largeIncreased
            Layout.rightMargin: Tokens.padding.largeIncreased
            Layout.bottomMargin: Tokens.spacing.extraSmall
            text: Tr.tr("Text recognition runs locally with tesseract, through the assistant's active vision model, or with OCR.space. Translation sends the recognised text to the service below.")
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.label.small
            wrapMode: Text.Wrap
        }

        SelectRow {
            first: true
            Layout.fillWidth: true
            label: Tr.tr("OCR service")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "ocrProvider"
            menuItems: root.ocrItems
            active: root.ocrItems[root.ocrValues.indexOf(root.ocrService)] ?? root.ocrItems[0]
            onSelected: item => {
                const index = root.ocrItems.indexOf(item);
                if (index !== -1)
                    GlobalConfig.aether.screenshotEditor.ocrProvider = root.ocrValues[index];
            }
        }

        TextFieldRow {
            visible: root.ocrService === "vision"
            Layout.fillWidth: true
            label: Tr.tr("OCR model")
            subtext: Tr.tr("Leave empty to use the assistant's current model. It must accept images.")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "ocrModel"
            value: GlobalConfig.aether.screenshotEditor.ocrModel
            placeholderText: Tr.tr("active model")
            onEditingFinished: value => {
                GlobalConfig.aether.screenshotEditor.ocrModel = value;
            }
        }

        TextFieldRow {
            visible: root.ocrService === "ocrspace"
            Layout.fillWidth: true
            label: Tr.tr("OCR API key")
            subtext: Tr.tr("OCR.space key; the free tier accepts images up to 1 MB.")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "ocrApiKey"
            value: GlobalConfig.aether.screenshotEditor.ocrApiKey
            secret: true
            onEditingFinished: value => {
                GlobalConfig.aether.screenshotEditor.ocrApiKey = value;
            }
        }

        TextFieldRow {
            visible: root.ocrService === "ocrspace"
            Layout.fillWidth: true
            label: Tr.tr("OCR language")
            subtext: Tr.tr("OCR.space code such as eng or chs; empty follows the system locale.")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "ocrLanguage"
            value: GlobalConfig.aether.screenshotEditor.ocrLanguage
            placeholderText: Tr.tr("auto")
            onEditingFinished: value => {
                GlobalConfig.aether.screenshotEditor.ocrLanguage = value;
            }
        }

        TextFieldRow {
            visible: root.ocrService !== "local"
            Layout.fillWidth: true
            label: Tr.tr("OCR endpoint")
            subtext: AiEndpoints.isInsecure(GlobalConfig.aether.screenshotEditor.ocrUrl) ? Tr.tr("Plain HTTP sends the API key unencrypted; use HTTPS or a localhost address") : Tr.tr("Leave empty for the service's default endpoint")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "ocrUrl"
            value: GlobalConfig.aether.screenshotEditor.ocrUrl
            placeholderText: root.ocrEndpointHint
            onEditingFinished: value => {
                GlobalConfig.aether.screenshotEditor.ocrUrl = value;
            }
        }

        SelectRow {
            Layout.fillWidth: true
            label: Tr.tr("Translation service")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "translateProvider"
            menuItems: root.providerItems
            active: root.providerItems[root.providerValues.indexOf(root.provider)] ?? root.providerItems[0]
            onSelected: item => {
                const index = root.providerItems.indexOf(item);
                if (index !== -1)
                    GlobalConfig.aether.screenshotEditor.translateProvider = root.providerValues[index];
            }
        }

        TextFieldRow {
            Layout.fillWidth: true
            label: Tr.tr("Target language")
            subtext: Tr.tr("Language code passed to the service, for example zh-CN or en")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "translateTarget"
            value: GlobalConfig.aether.screenshotEditor.translateTarget
            placeholderText: "zh-CN"
            onEditingFinished: value => {
                GlobalConfig.aether.screenshotEditor.translateTarget = value;
            }
        }

        TextFieldRow {
            visible: root.provider !== "google"
            Layout.fillWidth: true
            label: Tr.tr("API key")
            subtext: Tr.tr("Required by DeepL. Stored in shell.json; Google needs none.")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "translateApiKey"
            value: GlobalConfig.aether.screenshotEditor.translateApiKey
            secret: true
            onEditingFinished: value => {
                GlobalConfig.aether.screenshotEditor.translateApiKey = value;
            }
        }

        TextFieldRow {
            last: true
            Layout.fillWidth: true
            label: Tr.tr("Endpoint")
            subtext: AiEndpoints.isInsecure(GlobalConfig.aether.screenshotEditor.translateUrl) ? Tr.tr("Plain HTTP sends the API key unencrypted; use HTTPS or a localhost address") : Tr.tr("Leave empty for the service's default endpoint")
            configNode: GlobalConfig.aether.screenshotEditor
            propertyName: "translateUrl"
            value: GlobalConfig.aether.screenshotEditor.translateUrl
            placeholderText: root.endpointHint
            onEditingFinished: value => {
                GlobalConfig.aether.screenshotEditor.translateUrl = value;
            }
        }
    }
}
