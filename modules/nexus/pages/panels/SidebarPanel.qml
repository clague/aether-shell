pragma ComponentBehavior: Bound

import "../../../sidebar/aiendpoints.js" as AiEndpoints
import QtQuick
import QtQuick.Layouts
import Aether.Config
import Aether.I18n
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Sidebar")
    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.large

        SectionHeader {
            first: true
            text: Tr.tr("General")
        }

        ToggleRow {
            first: true
            text: Tr.tr("Enabled")
            configNode: root.targetConfig.sidebar
            propertyName: "enabled"
            checked: root.targetConfig.sidebar.enabled
            onToggled: {
                root.targetConfig.sidebar.enabled = checked;
            }
        }

        ToggleRow {
            text: Tr.tr("Show on hover")
            subtext: Tr.tr("Reveal when the cursor reaches the screen edge")
            checked: Config.sidebar.showOnHover
            onToggled: GlobalConfig.sidebar.showOnHover = checked
        }

        StepperRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            last: true
            label: Tr.tr("Drag threshold")
            subtext: Tr.tr("Pixels dragged before the sidebar opens")
            configNode: root.targetConfig.sidebar
            propertyName: "dragThreshold"
            value: root.targetConfig.sidebar.dragThreshold
            from: 0
            to: 200
            stepSize: 5
            onMoved: v => {
                root.targetConfig.sidebar.dragThreshold = v;
            }
        }

        // News
        SectionHeader {
            text: Tr.tr("News")
        }

        ToggleRow {
            Layout.fillWidth: true
            first: true
            last: true
            text: Tr.tr("Show News Tab")
            subtext: Tr.tr("Show the Arch Linux news tab in the sidebar")
            configNode: root.targetConfig.sidebar
            propertyName: "showNews"
            checked: root.targetConfig.sidebar.showNews !== false
            onToggled: {
                root.targetConfig.sidebar.showNews = checked;
            }
        }

        // AI Assistant
        SectionHeader {
            text: Tr.tr("AI Assistant")
        }

        ToggleRow {
            Layout.fillWidth: true
            first: true
            text: Tr.tr("Enable Assistant")
            subtext: Tr.tr("Show the AI Assistant in the sidebar")
            configNode: root.targetConfig.ai
            propertyName: "enableOllama"
            checked: root.targetConfig.ai.enableOllama
            onToggled: {
                root.targetConfig.ai.enableOllama = checked;
            }
        }

        ToggleRow {
            Layout.topMargin: Tokens.spacing.extraSmall / 2 - parent.spacing
            Layout.fillWidth: true
            text: Tr.tr("Enable Tool Usage")
            subtext: Tr.tr("Allow the assistant to search the web, take screenshots, etc.")
            configNode: root.targetConfig.ai
            propertyName: "enableCelestialMode"
            checked: root.targetConfig.ai.enableCelestialMode
            onToggled: {
                root.targetConfig.ai.enableCelestialMode = checked;
            }
        }

        TextFieldRow {
            label: Tr.tr("Ollama URL")
            subtext: Tr.tr("Base URL of the Ollama server")
            value: root.targetConfig.ai.ollamaUrl
            placeholderText: "http://localhost:11434"
            onEditingFinished: value => {
                root.targetConfig.ai.ollamaUrl = value || "http://localhost:11434";
                root.targetConfig.save();
            }
        }

        ToggleRow {
            Layout.fillWidth: true
            text: Tr.tr("Enable OpenRouter")
            subtext: Tr.tr("Use cloud models through the OpenRouter API")
            configNode: root.targetConfig.ai
            propertyName: "enableOpenRouter"
            checked: root.targetConfig.ai.enableOpenRouter
            onToggled: {
                root.targetConfig.ai.enableOpenRouter = checked;
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("OpenRouter URL")
            subtext: AiEndpoints.isInsecure(root.targetConfig.ai.openRouterUrl) ? Tr.tr("Plain HTTP sends the API key unencrypted; use HTTPS or a localhost address") : Tr.tr("Base URL of the OpenRouter API")
            value: root.targetConfig.ai.openRouterUrl
            placeholderText: "https://openrouter.ai/api/v1"
            onEditingFinished: value => {
                root.targetConfig.ai.openRouterUrl = value || "https://openrouter.ai/api/v1";
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("OpenRouter API key")
            subtext: Tr.tr("Bearer key used for OpenRouter requests")
            value: root.targetConfig.ai.openRouterApiKey
            secret: true
            placeholderText: "sk-or-..."
            onEditingFinished: value => {
                root.targetConfig.ai.openRouterApiKey = value;
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("OpenRouter model")
            subtext: Tr.tr("Model id used when the OpenRouter provider is active")
            value: root.targetConfig.ai.openRouterModel
            placeholderText: "openrouter/auto"
            onEditingFinished: value => {
                root.targetConfig.ai.openRouterModel = value || "openrouter/auto";
                root.targetConfig.save();
            }
        }

        ToggleRow {
            Layout.fillWidth: true
            text: Tr.tr("Enable OpenClaw")
            subtext: Tr.tr("Use a local OpenClaw gateway as the assistant backend")
            configNode: root.targetConfig.ai
            propertyName: "enableOpenClaw"
            checked: root.targetConfig.ai.enableOpenClaw
            onToggled: {
                root.targetConfig.ai.enableOpenClaw = checked;
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("OpenClaw gateway URL")
            subtext: AiEndpoints.isInsecure(root.targetConfig.ai.openClawUrl) ? Tr.tr("Plain HTTP sends the API key unencrypted; use HTTPS or a localhost address") : Tr.tr("Base URL of the OpenClaw gateway")
            value: root.targetConfig.ai.openClawUrl
            placeholderText: "http://127.0.0.1:18789"
            onEditingFinished: value => {
                root.targetConfig.ai.openClawUrl = value || "http://127.0.0.1:18789";
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("OpenClaw token")
            subtext: Tr.tr("Gateway bearer token used for authentication")
            value: root.targetConfig.ai.openClawToken
            secret: true
            placeholderText: Tr.tr("Gateway token")
            onEditingFinished: value => {
                root.targetConfig.ai.openClawToken = value;
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("OpenClaw model")
            subtext: Tr.tr("Model id used when the OpenClaw provider is active")
            value: root.targetConfig.ai.openClawModel
            placeholderText: "openclaw/default"
            onEditingFinished: value => {
                root.targetConfig.ai.openClawModel = value || "openclaw/default";
                root.targetConfig.save();
            }
        }

        ToggleRow {
            Layout.fillWidth: true
            text: Tr.tr("Enable custom API")
            subtext: Tr.tr("Use any OpenAI-compatible endpoint with your own key")
            configNode: root.targetConfig.ai
            propertyName: "enableCustom"
            checked: root.targetConfig.ai.enableCustom
            onToggled: {
                root.targetConfig.ai.enableCustom = checked;
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("Custom API URL")
            subtext: AiEndpoints.isInsecure(root.targetConfig.ai.customUrl) ? Tr.tr("Plain HTTP sends the API key unencrypted; use HTTPS or a localhost address") : Tr.tr("Base URL of the OpenAI-compatible API")
            value: root.targetConfig.ai.customUrl
            placeholderText: "https://api.example.com/v1"
            onEditingFinished: value => {
                root.targetConfig.ai.customUrl = value;
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            label: Tr.tr("Custom API key")
            subtext: Tr.tr("Bearer key sent to the custom endpoint")
            value: root.targetConfig.ai.customApiKey
            secret: true
            placeholderText: "sk-..."
            onEditingFinished: value => {
                root.targetConfig.ai.customApiKey = value;
                root.targetConfig.save();
            }
        }

        TextFieldRow {
            last: true
            label: Tr.tr("Custom API model")
            subtext: Tr.tr("Fallback model id when the endpoint does not list models")
            value: root.targetConfig.ai.customModel
            placeholderText: "model-id"
            onEditingFinished: value => {
                root.targetConfig.ai.customModel = value;
                root.targetConfig.save();
            }
        }
    }
}
