pragma ComponentBehavior: Bound

import QtQuick
import QtMultimedia
import Aether.Video

VideoOutput {
    id: root

    property alias source: player.source
    property alias playing: player.playing
    property alias unloadDelay: player.unloadDelay
    property alias hasPreview: player.hasPreview
    property alias previewPending: player.previewPending
    readonly property alias videoReady: player.videoReady

    signal previewFrameCaptured(frame: var)

    endOfStreamPolicy: VideoOutput.KeepLastFrame

    LiveVideoPlayer {
        id: player

        videoOutput: root
        onPreviewFrameCaptured: frame => root.previewFrameCaptured(frame)
    }
}
