import QtQuick
import QtQuick.Layouts
import Aether.Config
import Aether.I18n
import qs.components
import qs.services

Item {
    id: root

    required property var list

    readonly property string prompt: {
        const text = root.list.search.text;
        const aiPrefix = GlobalConfig.launcher.aiPrefix;
        return aiPrefix && text.startsWith(aiPrefix) ? text.slice(aiPrefix.length).trim() : "";
    }

    readonly property string providerLabel: {
        const p = GlobalConfig.ai.activeProvider || "ollama";
        if (p === "openrouter")
            return "OpenRouter";
        if (p === "openclaw")
            return "OpenClaw";
        if (p === "custom")
            return Tr.tr("Custom API");
        return "Ollama";
    }

    readonly property string modelLabel: {
        const p = GlobalConfig.ai.activeProvider || "ollama";
        if (p === "openrouter")
            return GlobalConfig.ai.openRouterModel || "openrouter/auto";
        if (p === "openclaw")
            return GlobalConfig.ai.openClawModel || "openclaw/default";
        if (p === "custom")
            return GlobalConfig.ai.customModel || "";
        return GlobalConfig.ai.defaultOllamaModel || "llama3";
    }

    function onClicked(): void {
        root.list.openAiPrompt(root.prompt);
    }

    implicitHeight: Tokens.sizes.launcher.itemHeight

    anchors.left: parent?.left
    anchors.right: parent?.right

    StateLayer {
        radius: Tokens.rounding.large
        onClicked: root.onClicked()
    }

    RowLayout {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        anchors.margins: Tokens.padding.medium
        spacing: Tokens.spacing.medium

        MaterialIcon {
            text: "auto_awesome"
            color: Colours.palette.m3primary
            fontStyle: Tokens.font.icon.extraLarge
            Layout.alignment: Qt.AlignVCenter
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.alignment: Qt.AlignVCenter
            spacing: 2

            StyledText {
                Layout.fillWidth: true
                text: root.prompt ? Tr.tr("Ask %1: %2").arg(root.providerLabel).arg(root.prompt) : Tr.tr("Ask %1 in a new chat").arg(root.providerLabel)
                font: Tokens.font.body.medium
                color: Colours.palette.m3onSurface
                elide: Text.ElideRight
            }

            StyledText {
                Layout.fillWidth: true
                text: root.prompt ? Tr.tr("Starts a new chat (%1) · Press Enter to send").arg(root.modelLabel) : Tr.tr("Type a question to start a new chat with %1").arg(root.modelLabel)
                font: Tokens.font.body.small
                color: Colours.palette.m3outline
                elide: Text.ElideRight
            }
        }
    }
}
