pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services

// Zero-subprocess RTX 5070 runtime power indicator (never calls nvidia-smi).
MaterialIcon {
    id: root

    required property color colour
    property string gpuState: "unknown"
    readonly property bool awake: gpuState === "active"

    animate: true
    text: awake ? "sports_esports" : "bedtime"
    color: awake ? Colours.palette.m3primary : root.colour
    opacity: awake ? 1.0 : 0.55
    fontStyle: Tokens.font.icon.medium
    fill: 1

    FileView {
        id: gpuFile

        path: "/sys/bus/pci/devices/0000:01:00.0/power/runtime_status"
        printErrors: false
        onLoaded: root.gpuState = text().trim()
        onLoadFailed: root.gpuState = "unknown"
    }

    Timer {
        interval: 10000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: gpuFile.reload()
    }
}
