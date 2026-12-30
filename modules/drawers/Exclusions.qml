pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Aether
import Aether.Config
import qs.modules.bar as Bar

Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar

    readonly property var screenConfig: GlobalConfig.forScreen(root.screen.name)
    readonly property int leftZone: screenConfig.bar.position === "left" ? root.bar.exclusiveZone : screenConfig.border.thickness
    readonly property int topZone: screenConfig.bar.position === "top" ? root.bar.exclusiveZone : screenConfig.border.thickness
    readonly property int rightZone: screenConfig.bar.position === "right" ? root.bar.exclusiveZone : screenConfig.border.thickness
    readonly property int bottomZone: screenConfig.bar.position === "bottom" ? root.bar.exclusiveZone : screenConfig.border.thickness

    LayerExclusion {
        screenName: root.screen.name
        edge: "left"
        exclusiveZone: root.leftZone
    }

    LayerExclusion {
        screenName: root.screen.name
        edge: "top"
        exclusiveZone: root.topZone
    }

    LayerExclusion {
        screenName: root.screen.name
        edge: "right"
        exclusiveZone: root.rightZone
    }

    LayerExclusion {
        screenName: root.screen.name
        edge: "bottom"
        exclusiveZone: root.bottomZone
    }
}
