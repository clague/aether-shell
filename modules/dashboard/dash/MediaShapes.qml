pragma ComponentBehavior: Bound

import QtQuick
import M3Shapes
import Aether.Config
import Aether.Services
import qs.services
import qs.services.cold

Item {
    id: root

    readonly property list<int> shapeTiers: [MaterialShape.Circle, MaterialShape.Cookie4Sided, MaterialShape.Cookie6Sided, MaterialShape.Cookie7Sided, MaterialShape.Cookie9Sided, MaterialShape.Cookie12Sided]

    readonly property list<string> colorPool: [Colours.palette.m3primary, Colours.palette.m3secondary, Colours.palette.m3tertiary, Colours.palette.m3primaryContainer, Colours.palette.m3secondaryContainer, Colours.palette.m3tertiaryContainer, Colours.palette.m3error]

    ServiceRef {
        service: root.visible ? AudioAnalysis.cava : null
    }

    MaterialShape {
        id: materialShape

        property real speedMultiplier: Config.dashboard.syncMediaShapesToBeat ? (Config.general.mediaGifSpeedAdjustment / 300) : 1.0

        function morph() {
            if (Config.dashboard.useMediaShapes && root.visible) {
                if (Config.dashboard.syncMediaShapesToBeat) {
                    materialShape.shape = root.shapeTiers[Math.floor(Math.random() * root.shapeTiers.length)];
                } else {
                    let bassValue = 0;
                    if (AudioAnalysis.cava && AudioAnalysis.cava.values && AudioAnalysis.cava.values.length > 2) {
                        bassValue = (AudioAnalysis.cava.values[0] + AudioAnalysis.cava.values[1] + AudioAnalysis.cava.values[2]) / 3.0;
                    }
                    bassValue = Math.min(1.0, bassValue * 1.3);
                    let tier = Math.floor(bassValue * root.shapeTiers.length);
                    if (tier >= root.shapeTiers.length)
                        tier = root.shapeTiers.length - 1;
                    if (tier < 0)
                        tier = 0;
                    materialShape.shape = root.shapeTiers[tier];
                }

                if (Config.dashboard.randomizeMediaShapeColors) {
                    materialShape.color = root.colorPool[Math.floor(Math.random() * root.colorPool.length)];
                } else {
                    materialShape.color = Colours.palette.m3primary;
                }
                materialShape.rotation = Math.random() * 360;
                beatAnim.restart();
            }
        }

        anchors.centerIn: parent
        implicitSize: Math.min(parent.width, parent.height) * 0.8

        shape: root.shapeTiers[0]
        color: Colours.palette.m3primary

        Behavior on color {
            ColorAnimation {
                duration: 150
            }
        }

        Timer {
            running: root.visible && Config.dashboard.useMediaShapes && (Players.active?.isPlaying ?? false)
            repeat: true
            interval: root.visible ? (60000 / Math.max(1, AudioAnalysis.beatTracker.bpm > 0 ? AudioAnalysis.beatTracker.bpm : 120)) * materialShape.speedMultiplier : 1000 // qmllint disable unresolved-type
            onTriggered: materialShape.morph()
        }

        Connections {
            function onBeat(bpm) {
                materialShape.morph();
            }

            enabled: root.visible
            target: root.visible ? AudioAnalysis.beatTracker : null
        }

        Behavior on rotation {
            NumberAnimation {
                duration: 250 * materialShape.speedMultiplier
                easing.type: Easing.OutElastic
            }
        }

        SequentialAnimation on scale {
            id: beatAnim

            running: false

            NumberAnimation {
                to: 1.15
                duration: 80 * materialShape.speedMultiplier
                easing.type: Easing.OutQuad
            }
            NumberAnimation {
                to: 1.0
                duration: 170 * materialShape.speedMultiplier
                easing.type: Easing.InOutQuad
            }
        }
    }
}
