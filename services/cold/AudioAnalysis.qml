pragma Singleton

import QtQuick
import Quickshell
import Aether.AudioAnalysis
import Aether.Config

Singleton {
    readonly property alias cava: cava
    readonly property alias beatTracker: beatTracker

    CavaProvider {
        id: cava

        bars: GlobalConfig.services.visualiserBars
    }

    BeatTracker {
        id: beatTracker
    }
}
