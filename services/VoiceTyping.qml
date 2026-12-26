pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import Aether
import Aether.I18n
import qs.utils

Singleton {
    id: root

    enum State {
        Idle = 0,
        Listening = 1,
        Paused = 2,
        Transcribing = 3,
        Done = 4
    }

    property int state: VoiceTyping.State.Idle
    readonly property bool active: state !== VoiceTyping.State.Idle
    readonly property bool isListening: state === VoiceTyping.State.Listening
    readonly property bool isPaused: state === VoiceTyping.State.Paused
    readonly property bool isTranscribing: state === VoiceTyping.State.Transcribing
    readonly property bool isDone: state === VoiceTyping.State.Done

    property real pillX: -1
    property real pillY: 16
    property bool customPosition: false

    property real audioLevel: 0.0
    property var barLevels: [0.0, 0.0, 0.0, 0.0]
    property string liveTranscript: ""
    property string lastCommittedText: ""
    property string transcribedText: ""
    property bool showingCommitPreview: false
    property string errorText: ""

    readonly property string scriptPath: Quickshell.shellPath("scripts/voice-type.py")

    readonly property string statusText: {
        switch (state) {
        case VoiceTyping.State.Listening:
            if (liveTranscript)
                return liveTranscript;
            if (showingCommitPreview && lastCommittedText)
                return lastCommittedText;
            return Tr.tr("Listening");
        case VoiceTyping.State.Paused:
            return Tr.tr("Paused");
        case VoiceTyping.State.Transcribing:
            return liveTranscript ? liveTranscript : Tr.tr("Transcribing");
        default:
            return "";
        }
    }

    signal pillPositionChanged

    function savePosition(x: real, y: real): void {
        pillX = Math.round(x);
        pillY = Math.round(y);
        customPosition = true;
        saveState();
        root.pillPositionChanged();
    }

    function resetPosition(): void {
        pillX = -1;
        pillY = 16;
        customPosition = false;
        saveState();
        root.pillPositionChanged();
    }

    function saveState(): void {
        stateFile.setText(JSON.stringify({
            x: pillX,
            y: pillY,
            custom: customPosition
        }, null, 2));
    }

    function resetLevels(): void {
        audioLevel = 0.0;
        barLevels = [0.0, 0.0, 0.0, 0.0];
    }

    function clearTranscript(): void {
        liveTranscript = "";
        transcribedText = "";
        lastCommittedText = "";
        showingCommitPreview = false;
        resetLevels();
    }

    function start(): void {
        if (backendProc.running)
            return;
        root.errorText = "";
        commitPreviewTimer.stop();
        clearTranscript();
        state = VoiceTyping.State.Listening;
        startBackendRecord();
    }

    function pause(): void {
        if (!isListening)
            return;
        state = VoiceTyping.State.Paused;
        resetLevels();
        pauseBackendRecord();
    }

    function resume(): void {
        if (!isPaused)
            return;
        state = VoiceTyping.State.Listening;
        resumeBackendRecord();
    }

    function togglePause(): void {
        if (isListening)
            pause();
        else if (isPaused)
            resume();
    }

    function toggle(): void {
        if (backendProc.running || active)
            finish();
        else
            start();
    }

    function cancel(): void {
        commitPreviewTimer.stop();
        clearTranscript();
        stopBackend(true);
        state = VoiceTyping.State.Idle;
    }

    function finish(): void {
        if (!active && !backendProc.running)
            return;
        commitPreviewTimer.stop();
        showingCommitPreview = false;
        liveTranscript = "";
        transcribedText = "";
        lastCommittedText = "";
        resetLevels();
        stopBackend(false);
        state = VoiceTyping.State.Idle;
    }

    function onTranscriptionFinished(text: string): void {
        commitPreviewTimer.stop();
        showingCommitPreview = false;
        liveTranscript = "";
        transcribedText = text.trim();
        resetLevels();
        state = VoiceTyping.State.Idle;
    }

    function startBackendRecord(): void {
        backendProc.command = ["python3", "-u", root.scriptPath, "start"];
        backendProc.running = true;
    }

    function pauseBackendRecord(): void {
        Quickshell.execDetached(["python3", root.scriptPath, "pause"]);
    }

    function resumeBackendRecord(): void {
        Quickshell.execDetached(["python3", root.scriptPath, "resume"]);
    }

    function stopBackend(cancelOnly: bool): void {
        Quickshell.execDetached(["python3", root.scriptPath, cancelOnly ? "cancel" : "finish"]);
    }

    Timer {
        id: commitPreviewTimer

        interval: 1600
        onTriggered: root.showingCommitPreview = false
    }

    FileView {
        id: stateFile

        path: `${Paths.state}/voice-pill.json`
        printErrors: false

        onLoaded: {
            try {
                const data = JSON.parse(text());
                if (data && typeof data.x === "number" && typeof data.y === "number") {
                    root.pillX = data.x;
                    root.pillY = data.y;
                    root.customPosition = Boolean(data.custom);
                    root.pillPositionChanged();
                }
            } catch (e) {
                // Ignore corrupt or empty state; the default top-center position is used.
            }
        }
    }

    Process {
        id: backendProc

        onExited: {
            root.resetLevels();
            root.state = VoiceTyping.State.Idle;
        }

        stderr: SplitParser {
            onRead: data => console.log("[VoiceTyping/err]", data)
        }

        stdout: SplitParser {
            onRead: data => {
                const line = data.trim();
                if (line.startsWith("ERROR:")) {
                    root.errorText = line.slice(6).trim();
                    Toaster.toast(Tr.tr("Voice typing unavailable"), root.errorText, "mic_off");
                } else if (line.startsWith("WARN:")) {
                    console.log("[VoiceTyping]", line.slice(5).trim());
                } else if (line.startsWith("PARTIAL:")) {
                    root.liveTranscript = line.slice(8).trim();
                } else if (line.startsWith("COMMIT_TEXT:")) {
                    root.transcribedText = line.slice(12).trim();
                    root.lastCommittedText = root.transcribedText;
                    root.liveTranscript = "";
                    if (root.transcribedText) {
                        root.showingCommitPreview = true;
                        commitPreviewTimer.restart();
                    }
                } else if (line.startsWith("COMMIT_UNDO:")) {
                    root.transcribedText = "Undo";
                    root.lastCommittedText = "Undo";
                    root.liveTranscript = "";
                    root.showingCommitPreview = true;
                    commitPreviewTimer.restart();
                } else if (line.startsWith("TEXT:")) {
                    root.onTranscriptionFinished(line.slice(5));
                } else if (line.startsWith("LEVELS:")) {
                    const parts = line.slice(7).split(",");
                    if (parts.length === 4) {
                        const b0 = parseFloat(parts[0]) || 0.0;
                        const b1 = parseFloat(parts[1]) || 0.0;
                        const b2 = parseFloat(parts[2]) || 0.0;
                        const b3 = parseFloat(parts[3]) || 0.0;
                        root.barLevels = [b0, b1, b2, b3];
                        root.audioLevel = (b0 + b1 + b2 + b3) / 4.0;
                    }
                } else if (line.startsWith("LEVEL:")) {
                    const level = parseFloat(line.slice(6));
                    if (!isNaN(level)) {
                        root.audioLevel = level;
                        root.barLevels = [level * 0.85, level * 1.25, level * 1.10, level * 0.75];
                    }
                } else if (line === "AUTO_PAUSE") {
                    root.pause();
                }
            }
        }
    }
}
