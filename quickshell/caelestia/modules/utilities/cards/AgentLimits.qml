pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import qs.components
import qs.services

// Zero-polling AI agent limits card backed by Omarchy's usage JSON files
// (~/.local/state/omarchy/agents/usage/*.json). Refreshes via FileView watching
// and only runs `omarchy agent usage update --limits-only` when the user clicks refresh.
StyledRect {
    id: root

    readonly property string usageDir: `${Quickshell.env("XDG_STATE_HOME") || `${Quickshell.env("HOME")}/.local/state`}/omarchy/agents/usage`
    readonly property real nonAnimHeight: layout.implicitHeight + Tokens.padding.large * 2

    property var rows: []
    property var agentData: ({})

    function rebuildRows(): void {
        const order = ["codex", "claude", "grok", "amp"];
        const out = [];
        for (const id of order) {
            const d = agentData[id];
            if (!d || !Array.isArray(d.limits) || d.limits.length === 0)
                continue;
            const agentName = d.name || id;
            for (const lim of d.limits) {
                const rawPct = typeof lim.percent === "number" ? lim.percent : NaN;
                if (isNaN(rawPct))
                    continue;
                // Omarchy stores 0..1 ratio (clamp safely in case a collector reports 0..100).
                const pct = Math.max(0, Math.min(1, rawPct > 1 ? rawPct / 100 : rawPct));
                out.push({
                    key: `${id}:${lim.label || ""}`,
                    agent: agentName,
                    label: lim.label || "Limit",
                    percent: pct,
                    resetsAt: lim.resetsAt || ""
                });
            }
        }
        rows = out;
    }

    function loadAgent(id: string, raw: string): void {
        try {
            const copy = Object.assign({}, agentData);
            copy[id] = JSON.parse(raw);
            agentData = copy;
            rebuildRows();
        } catch (e) {}
    }

    function formatReset(iso: string): string {
        if (!iso)
            return "";
        const ms = Date.parse(iso) - Date.now();
        if (isNaN(ms) || ms <= 0)
            return "resetting";
        const mins = Math.floor(ms / 60000);
        if (mins < 60)
            return `${mins}m`;
        const hrs = Math.floor(mins / 60);
        if (hrs < 48)
            return `${hrs}h ${mins % 60}m`;
        return `${Math.floor(hrs / 24)}d`;
    }

    implicitHeight: nonAnimHeight
    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer
    clip: true

    FileView {
        path: `${root.usageDir}/codex.json`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadAgent("codex", text())
    }

    FileView {
        path: `${root.usageDir}/claude.json`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadAgent("claude", text())
    }

    FileView {
        path: `${root.usageDir}/grok.json`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadAgent("grok", text())
    }

    FileView {
        path: `${root.usageDir}/amp.json`
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: root.loadAgent("amp", text())
    }

    Process {
        id: refreshProc

        command: ["omarchy", "agent", "usage", "update", "--limits-only"]
    }

    ColumnLayout {
        id: layout

        anchors.fill: parent
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.small

        RowLayout {
            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledRect {
                implicitWidth: implicitHeight
                implicitHeight: headerIcon.implicitHeight + Tokens.padding.medium

                radius: Tokens.rounding.full
                color: Colours.palette.m3secondaryContainer

                MaterialIcon {
                    id: headerIcon

                    anchors.centerIn: parent
                    text: "bolt"
                    color: Colours.palette.m3onSecondaryContainer
                    fontStyle: Tokens.font.icon.medium
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: "Agent limits"
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            StyledRect {
                implicitWidth: implicitHeight
                implicitHeight: refreshIcon.implicitHeight + Tokens.padding.small * 2
                radius: Tokens.rounding.full
                color: refreshMouse.containsMouse ? Colours.palette.m3surfaceContainerHighest : "transparent"

                MaterialIcon {
                    id: refreshIcon

                    anchors.centerIn: parent
                    text: "refresh"
                    color: Colours.palette.m3onSurfaceVariant
                    fontStyle: Tokens.font.icon.medium
                    opacity: refreshProc.running ? 0.4 : 1
                }

                MouseArea {
                    id: refreshMouse

                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    enabled: !refreshProc.running
                    onClicked: refreshProc.running = true
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            visible: root.rows.length === 0
            text: "No limit data yet — click refresh"
            color: Colours.palette.m3onSurfaceVariant
            font: Tokens.font.body.small
        }

        Repeater {
            model: root.rows

            ColumnLayout {
                id: rowItem

                required property var modelData
                readonly property bool nearFull: modelData.percent >= 0.85

                Layout.fillWidth: true
                spacing: 3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Tokens.spacing.small

                    StyledText {
                        Layout.fillWidth: true
                        text: `${rowItem.modelData.agent} · ${rowItem.modelData.label}`
                        color: Colours.palette.m3onSurfaceVariant
                        font: Tokens.font.body.small
                        elide: Text.ElideRight
                    }

                    StyledText {
                        readonly property string resetText: root.formatReset(rowItem.modelData.resetsAt)
                        text: resetText ? `${Math.round(rowItem.modelData.percent * 100)}% · ${resetText}` : `${Math.round(rowItem.modelData.percent * 100)}%`
                        color: rowItem.nearFull ? Colours.palette.m3error : Colours.palette.m3onSurface
                        font: Tokens.font.mono.small
                    }
                }

                StyledRect {
                    Layout.fillWidth: true
                    implicitHeight: 5
                    radius: Tokens.rounding.full
                    color: Colours.palette.m3surfaceContainerHighest

                    StyledRect {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: parent.width * rowItem.modelData.percent
                        radius: Tokens.rounding.full
                        color: rowItem.nearFull ? Colours.palette.m3error : Colours.palette.m3primary
                    }
                }
            }
        }
    }

    Behavior on implicitHeight {
        Anim {}
    }
}
