import QtQuick
import QtQuick.Layouts
import Aether.Config
import Aether.I18n
import qs.services
import qs.modules.nexus.common

PageBase {
    id: root

    title: Tr.tr("Voice typing")

    isSubPage: true

    ColumnLayout {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        width: root.cappedWidth
        spacing: Tokens.spacing.extraSmall / 2

        SectionHeader {
            first: true
            text: Tr.tr("Status & control")
        }

        InfoRow {
            first: true
            icon: "mic"
            iconColour: VoiceTyping.errorText ? Colours.palette.m3error : VoiceTyping.active ? Colours.palette.m3primary : Colours.palette.m3onSurfaceVariant
            label: Tr.tr("Engine state")
            subtext: VoiceTyping.errorText ? VoiceTyping.errorText : VoiceTyping.isListening ? Tr.tr("Listening for speech...") : VoiceTyping.isPaused ? Tr.tr("Temporarily paused") : VoiceTyping.isTranscribing ? Tr.tr("Transcribing speech...") : Tr.tr("Ready to dictate")
            value: VoiceTyping.errorText ? Tr.tr("Unavailable") : VoiceTyping.isListening ? Tr.tr("Listening") : VoiceTyping.isPaused ? Tr.tr("Paused") : VoiceTyping.isTranscribing ? Tr.tr("Transcribing") : Tr.tr("Idle")
        }

        InfoRow {
            icon: "keyboard"
            label: Tr.tr("Keyboard shortcut")
            subtext: Tr.tr("Global keybind to toggle voice typing anywhere")
            value: "Super + Shift + V"
        }

        RowButton {
            last: true
            icon: VoiceTyping.active ? "stop" : "mic"
            text: VoiceTyping.active ? Tr.tr("Stop voice typing") : Tr.tr("Start voice typing")
            subtext: VoiceTyping.active ? Tr.tr("Stop recording and close the floating pill") : Tr.tr("Summon the pill and dictate into the focused window")
            onClicked: VoiceTyping.toggle()
        }

        SectionHeader {
            text: Tr.tr("Requirements")
        }

        InfoRow {
            first: true
            icon: "memory"
            label: Tr.tr("Whisper server")
            subtext: Tr.tr("Local whisper.cpp server exposing /inference and /health")
            value: "127.0.0.1:8089"
        }

        InfoRow {
            icon: "keyboard"
            label: Tr.tr("Text injection")
            subtext: Tr.tr("Required to type the transcription into the focused window")
            value: "wtype"
        }

        InfoRow {
            icon: "graphic_eq"
            label: Tr.tr("Voice activity detection")
            subtext: Tr.tr("Silero VAD is used when installed; an energy threshold is the fallback")
            value: "Silero / energy"
        }

        InfoRow {
            last: true
            icon: "terminal"
            label: Tr.tr("Audio capture")
            subtext: Tr.tr("Uses the default PipeWire source through pw-record or parec")
            value: "PipeWire"
        }

        SectionHeader {
            text: Tr.tr("Floating pill")
        }

        InfoRow {
            first: true
            icon: "open_with"
            label: Tr.tr("Pill position")
            subtext: VoiceTyping.customPosition ? Tr.tr("Custom coordinates on screen (drag the pill to reposition)") : Tr.tr("Default position centered in the top bar")
            value: VoiceTyping.customPosition ? `${VoiceTyping.pillX}, ${VoiceTyping.pillY}` : Tr.tr("Centered")
        }

        RowButton {
            last: true
            icon: "restart_alt"
            text: Tr.tr("Reset pill position")
            subtext: Tr.tr("Reset the pill back to the default top-center position")
            disabled: !VoiceTyping.customPosition
            onClicked: VoiceTyping.resetPosition()
        }

        SectionHeader {
            text: Tr.tr("Smart formatting")
        }

        InfoRow {
            first: true
            icon: "format_quote"
            label: Tr.tr("Spoken punctuation")
            subtext: Tr.tr("Say 'period', 'comma', 'question mark', 'colon' or 'dash'")
            value: Tr.tr("Active")
        }

        InfoRow {
            icon: "keyboard_return"
            label: Tr.tr("Spoken newlines")
            subtext: Tr.tr("Say 'new line' or 'new paragraph' to insert line breaks")
            value: Tr.tr("Active")
        }

        InfoRow {
            icon: "format_size"
            label: Tr.tr("Sentence capitalization")
            subtext: Tr.tr("Capitalize the first word of each sentence automatically")
            value: Tr.tr("Active")
        }

        InfoRow {
            last: true
            icon: "undo"
            label: Tr.tr("Spoken undo")
            subtext: Tr.tr("Say 'undo that' to revert the most recent dictated phrase")
            value: Tr.tr("Active")
        }
    }
}
