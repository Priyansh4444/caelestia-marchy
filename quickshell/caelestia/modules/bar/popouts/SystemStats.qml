pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services

// Lightweight live system glance panel (reads /sys and /proc directly — zero subprocesses).
ColumnLayout {
    id: root

    property string gpuState: "unknown"
    property string memText: "--"
    property string loadText: "--"
    property string tailscaleState: "unknown"

    spacing: Tokens.spacing.small

    function refreshAll(): void {
        gpuFile.reload();
        memFile.reload();
        loadFile.reload();
        tsFile.reload();
    }

    FileView {
        id: gpuFile

        path: "/sys/bus/pci/devices/0000:01:00.0/power/runtime_status"
        printErrors: false
        onLoaded: root.gpuState = text().trim()
        onLoadFailed: root.gpuState = "unknown"
    }

    FileView {
        id: memFile

        path: "/proc/meminfo"
        printErrors: false
        onLoaded: {
            let total = 0;
            let avail = 0;
            for (const line of text().split("\n")) {
                if (line.startsWith("MemTotal:"))
                    total = parseInt(line.split(/\s+/)[1], 10);
                else if (line.startsWith("MemAvailable:"))
                    avail = parseInt(line.split(/\s+/)[1], 10);
            }
            if (total > 0) {
                const usedGiB = (total - avail) / 1048576;
                const availGiB = avail / 1048576;
                root.memText = `${availGiB.toFixed(1)} GiB free · ${usedGiB.toFixed(1)} used`;
            }
        }
    }

    FileView {
        id: loadFile

        path: "/proc/loadavg"
        printErrors: false
        onLoaded: {
            const parts = text().trim().split(/\s+/);
            if (parts.length >= 3)
                root.loadText = `${parts[0]}  ${parts[1]}  ${parts[2]}`;
        }
    }

    FileView {
        id: tsFile

        path: "/sys/class/net/tailscale0/carrier"
        printErrors: false
        onLoaded: root.tailscaleState = text().trim() === "1" ? "Connected" : "Idle"
        onLoadFailed: root.tailscaleState = "Off"
    }

    Timer {
        interval: 2000
        running: root.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refreshAll()
    }

    StyledText {
        text: "System"
        font: Tokens.font.title.small
        color: Colours.palette.m3onSurface
    }

    GridLayout {
        columns: 2
        columnSpacing: Tokens.spacing.large
        rowSpacing: Tokens.spacing.extraSmall

        StyledText {
            text: "RTX 5070"
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
        }
        StyledText {
            text: root.gpuState === "suspended" ? "Sleeping (D3cold)" : root.gpuState === "active" ? "Active" : root.gpuState
            font: Tokens.font.mono.small
            color: root.gpuState === "active" ? Colours.palette.m3primary : Colours.palette.m3onSurface
        }

        StyledText {
            text: "Memory"
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
        }
        StyledText {
            text: root.memText
            font: Tokens.font.mono.small
            color: Colours.palette.m3onSurface
        }

        StyledText {
            text: "Load"
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
        }
        StyledText {
            text: root.loadText
            font: Tokens.font.mono.small
            color: Colours.palette.m3onSurface
        }

        StyledText {
            text: "Tailscale"
            font: Tokens.font.body.small
            color: Colours.palette.m3onSurfaceVariant
        }
        StyledText {
            text: root.tailscaleState
            font: Tokens.font.mono.small
            color: root.tailscaleState === "Connected" ? Colours.palette.m3primary : Colours.palette.m3onSurface
        }
    }
}
