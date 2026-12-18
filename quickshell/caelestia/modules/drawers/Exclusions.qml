pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components.containers
import qs.modules.bar as Bar

Scope {
    id: root

    required property ShellScreen screen
    required property Bar.BarWrapper bar

    readonly property int borderThickness: GlobalConfig.forScreen(root.screen.name).border.thickness

    Loader {
        active: root.bar.exclusiveZone > 0
        sourceComponent: ExclusionZone {
            anchors.left: true
            exclusiveZone: root.bar.exclusiveZone
        }
    }

    Loader {
        active: root.borderThickness > 0
        sourceComponent: ExclusionZone {
            anchors.top: true
        }
    }

    Loader {
        active: root.borderThickness > 0
        sourceComponent: ExclusionZone {
            anchors.right: true
        }
    }

    Loader {
        active: root.borderThickness > 0
        sourceComponent: ExclusionZone {
            anchors.bottom: true
        }
    }

    component ExclusionZone: StyledWindow {
        screen: root.screen
        name: "border-exclusion"
        exclusiveZone: contentItem.Config.border.thickness
        mask: Region {}
        implicitWidth: 1
        implicitHeight: 1
    }
}
