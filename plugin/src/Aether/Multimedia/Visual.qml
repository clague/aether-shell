pragma ComponentBehavior: Bound

import QtQuick
import Aether.Config
import Aether.Multimedia

Item {
    id: root

    property alias source: vis.source
    property alias fillMode: vis.fillMode
    property alias playing: vis.playing
    property alias unloadDelay: vis.unloadDelay
    readonly property alias type: vis.type
    property bool animate: true
    readonly property bool ready: vis.videoReady || image.status === Image.Ready

    opacity: !animate || ready ? 1 : 0
    clip: true

    Behavior on opacity {
        NumberAnimation {
            duration: Tokens.anim.durations.expressiveDefaultEffects
            easing: Tokens.anim.expressiveDefaultEffects
        }
    }

    VisualSource {
        id: vis

        sizeSource: root
    }

    Loader {
        id: videoOut

        function ensureVideoComponent(): void {
            if (!active || sourceComponent)
                return;
            const comp = Qt.createComponent("Aether.Video", "LiveVideo");
            if (comp.status === Component.Ready)
                sourceComponent = comp;
            else
                console.warn("Failed to load Aether.Video/LiveVideo:", comp.errorString());
        }

        x: vis.imageRect.x
        y: vis.imageRect.y
        width: vis.imageRect.width
        height: vis.imageRect.height

        active: vis.type === VisualSource.Live
        onActiveChanged: ensureVideoComponent()
        Component.onCompleted: ensureVideoComponent()
    }

    Binding {
        when: videoOut.item !== null
        target: videoOut.item
        property: "source"
        value: vis.videoUrl
    }

    Binding {
        when: videoOut.item !== null
        target: videoOut.item
        property: "playing"
        value: vis.playing
    }

    Binding {
        when: videoOut.item !== null
        target: videoOut.item
        property: "unloadDelay"
        value: vis.unloadDelay
    }

    Binding {
        when: videoOut.item !== null
        target: videoOut.item
        property: "fillMode"
        value: vis.fillMode
    }

    Binding {
        when: videoOut.item !== null
        target: videoOut.item
        property: "hasPreview"
        value: vis.hasPreview
    }

    Binding {
        when: videoOut.item !== null
        target: videoOut.item
        property: "previewPending"
        value: vis.previewPending
    }

    Connections {
        function onPreviewFrameCaptured(frame: var): void {
            vis.handleVideoFrame(frame);
        }

        target: videoOut.item
        ignoreUnknownSignals: true
    }

    Image {
        id: image

        x: vis.imageRect.x
        y: vis.imageRect.y
        width: vis.imageRect.width
        height: vis.imageRect.height

        source: vis.imagePath
        sourceSize: vis.sourceSize
        asynchronous: true
        autoTransform: true
        fillMode: vis.fillMode
    }
}
