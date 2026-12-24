import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland

Item {
    id: root

    property var captureSource: null
    property var sourceRevision: null
    property string sourceTitle: ""
    property bool live: false
    property bool smoothScaling: false
    property bool highQualityScaling: false
    property int stabilizeDelay: 150
    property size constraintSize: Qt.size(-1, -1)
    property bool _isStable: false
    property bool _awaitingStop: false
    property bool _hadContent: false
    property int _retryCount: 0

    readonly property bool _isValidSource: {
        const src = root.captureSource;
        if (!src)
            return false;

        if (typeof src.width === "number" && src.width <= 0)
            return false;
        if (typeof src.height === "number" && src.height <= 0)
            return false;

        if (src.size !== undefined) {
            if (typeof src.size.width === "number" && src.size.width <= 0)
                return false;
            if (typeof src.size.height === "number" && src.size.height <= 0)
                return false;
        }

        if (src.hasBuffer !== undefined && !src.hasBuffer)
            return false;
        if (src.bufferSize !== undefined) {
            if (typeof src.bufferSize.width === "number" && src.bufferSize.width <= 0)
                return false;
            if (typeof src.bufferSize.height === "number" && src.bufferSize.height <= 0)
                return false;
        }

        return true;
    }

    readonly property var _effectiveSource: (root._isStable && root._isValidSource) ? root.captureSource : null

    function pauseUntilHyprlandStops(): void {
        if (!root._isValidSource || !root.captureSource)
            return;
        root._awaitingStop = true;
        root._isStable = false;
        stableTimer.stop();
        stopFallbackTimer.restart();
    }

    function resumeAfterStop(): void {
        if (!root._awaitingStop)
            return;
        root._awaitingStop = false;
        stopFallbackTimer.stop();
        if (root._isValidSource && root.captureSource)
            stableTimer.restart();
    }

    implicitWidth: view.implicitWidth
    implicitHeight: view.implicitHeight

    onCaptureSourceChanged: {
        root._awaitingStop = false;
        root._hadContent = false;
        root._isStable = false;
        root._retryCount = 0;
        stopFallbackTimer.stop();
        if (root._isValidSource) {
            stableTimer.restart();
        } else {
            stableTimer.stop();
        }
    }

    on_IsValidSourceChanged: {
        if (!root._isValidSource) {
            root._awaitingStop = false;
            root._hadContent = false;
            root._isStable = false;
            root._retryCount = 0;
            stableTimer.stop();
            stopFallbackTimer.stop();
        } else if (root.captureSource && !root._isStable && !root._awaitingStop) {
            stableTimer.restart();
        }
    }

    onSourceRevisionChanged: {
        if (!root.captureSource)
            return;
        root._retryCount = 0;
        if (root._isStable && view.hasContent) {
            root.pauseUntilHyprlandStops();
        } else {
            root._isStable = false;
            if (root._isValidSource && !root._awaitingStop)
                stableTimer.restart();
            else
                stableTimer.stop();
        }
    }

    Timer {
        id: stableTimer

        interval: root.stabilizeDelay
        repeat: false
        onTriggered: root._isStable = true
    }

    // A mover can drop the old export right as the new card creates its context.
    // If Hyprland never reports content, destroy and recreate the context.
    Timer {
        id: retryTimer

        interval: 450
        repeat: true
        running: root.live && root._isStable && root._effectiveSource !== null && !view.hasContent && root._retryCount < 3
        onTriggered: {
            root._retryCount++;
            root._isStable = false;
            stableTimer.restart();
        }
    }

    // Hyprland normally emits the screencastv2 stop after ending a recording, but a
    // missed event must not leave the preview blank forever.
    Timer {
        id: stopFallbackTimer

        interval: 600
        repeat: false
        onTriggered: root.resumeAfterStop()
    }

    Connections {
        function onRawEvent(event: HyprlandEvent): void {
            if (!root._awaitingStop)
                return;
            if (event.name !== "screencastv2" || !event.data.startsWith("0,window"))
                return;
            if (root.sourceTitle.length > 0 && event.data !== `0,window,${root.sourceTitle}`)
                return;
            root.resumeAfterStop();
        }

        target: Hyprland
    }

    ScreencopyView {
        id: view

        // ScreencopyView samples its full-resolution capture with one bilinear tap;
        // at card size that aliases the preview. Render through a supersampled,
        // mipmapped layer to pre-filter the downscale.
        readonly property real dpr: (QsWindow.window as QsWindow)?.devicePixelRatio ?? 1
        readonly property real layerScale: {
            const targetW = Math.max(1, width * dpr);
            const targetH = Math.max(1, height * dpr);
            const sourceW = view.sourceSize.width;
            const sourceH = view.sourceSize.height;
            if (sourceW > 0 && sourceH > 0)
                return Math.max(1, Math.min(4, sourceW / targetW, sourceH / targetH));
            return 4;
        }

        anchors.fill: parent
        captureSource: root._effectiveSource
        live: root.live && root._effectiveSource !== null
        smooth: root.smoothScaling
        constraintSize: root.constraintSize
        layer.enabled: root.highQualityScaling
        layer.smooth: root.highQualityScaling
        layer.mipmap: root.highQualityScaling
        layer.textureSize: Qt.size(Math.ceil(width * dpr * layerScale), Math.ceil(height * dpr * layerScale))

        onHasContentChanged: {
            if (view.hasContent) {
                root._hadContent = true;
                root._awaitingStop = false;
                root._retryCount = 0;
            } else if (root._hadContent && root._isStable && root._isValidSource) {
                root._hadContent = false;
                root.pauseUntilHyprlandStops();
            }
        }
    }
}
