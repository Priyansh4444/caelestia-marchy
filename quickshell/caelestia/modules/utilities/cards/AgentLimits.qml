pragma ComponentBehavior: Bound

import Qt.labs.folderlistmodel
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import qs.components
import qs.components.controls
import qs.services
import "AgentUsage.js" as Usage

StyledRect {
    id: root

    required property real availableHeight
    readonly property real nonAnimHeight: layout.implicitHeight + 2 * layout.anchors.margins
    readonly property string stateDir: Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state"
    readonly property string assets: (Quickshell.env("OMARCHY_PATH") || "/usr/share/omarchy") + "/shell/plugins/agents/assets"
    property var providers: []
    property string expandedId: ""

    implicitHeight: nonAnimHeight
    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer
    clip: true

    // The Utilities loader owns these readers. Closing the drawer releases every watch.
    Instantiator {
        id: readers

        model: FolderListModel {
            folder: "file://" + root.stateDir + "/omarchy/agents/usage"
            nameFilters: ["*.json"]
            showDirs: false
        }

        delegate: FileView {
            required property string fileName
            required property string filePath
            required property date fileModified
            readonly property string agentId: fileName.slice(0, -5)
            readonly property bool included: Usage.isVisible(agentId)
            // Omitted files are complete immediately, so they never block collect().
            readonly property var record: included ? loadedRecord : null
            property var loadedRecord

            path: included ? filePath : ""
            printErrors: false
            // Empty collectors only need the folder's modification notifications.
            watchChanges: !!record
            onFileModifiedChanged: {
                if (included && record === null)
                    reload();
            }
            onFileChanged: reload()
            onLoaded: loadedRecord = Usage.parse(agentId, text())
            onLoadFailed: loadedRecord = null
            onRecordChanged: Qt.callLater(root.collect)
        }

        onObjectRemoved: Qt.callLater(root.collect)
    }

    function collect(): void {
        const next = [];
        for (let i = 0; i < readers.count; ++i) {
            const record = readers.objectAt(i)?.record;
            // FolderListModel can reset all delegates for a single rename. Publish
            // one complete snapshot once every file has loaded or failed.
            if (record === undefined)
                return;
            if (record)
                next.push(record);
        }
        next.sort(Usage.compare);
        if (JSON.stringify(next) !== JSON.stringify(providers))
            providers = next;
    }

    FolderListModel {
        id: logos

        folder: "file://" + root.assets
        nameFilters: ["*.svg"]
        showDirs: false

        function forAgent(id: string): url {
            if (status !== FolderListModel.Ready)
                return "";
            const base = "file://" + root.assets + "/" + id;
            if (Colours.light && indexOf(base + "-light.svg") >= 0)
                return base + "-light.svg";
            return indexOf(base + ".svg") >= 0 ? base + ".svg" : "";
        }
    }

    Process {
        id: refresh

        command: ["omarchy", "agent", "usage", "update", "--limits-only"]
        onExited: {
            // Collectors replace files by rename, including previously empty records.
            for (let i = 0; i < readers.count; ++i) {
                const reader = readers.objectAt(i);
                if (reader?.included)
                    reader.reload();
            }
        }
    }

    ColumnLayout {
        id: layout

        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Tokens.padding.large
        spacing: Tokens.spacing.medium

        RowLayout {
            id: header

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledRect {
                implicitWidth: implicitHeight
                implicitHeight: icon.implicitHeight + Tokens.padding.large
                radius: Tokens.rounding.full
                color: Colours.palette.m3secondaryContainer

                MaterialIcon {
                    id: icon

                    anchors.centerIn: parent
                    text: "monitoring"
                    color: Colours.palette.m3onSecondaryContainer
                    fontStyle: Tokens.font.icon.large
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0

                StyledText {
                    Layout.fillWidth: true
                    text: Tr.tr("Agent limits")
                    font: Tokens.font.body.medium
                    elide: Text.ElideRight
                }

                StyledText {
                    Layout.fillWidth: true
                    text: {
                        if (refresh.running)
                            return Tr.tr("Refreshing limits…");
                        if (!root.providers.length)
                            return Tr.tr("Refresh to load limits");
                        return root.providers.length === 1 ? Tr.tr("Quota used · 1 provider") : Tr.tr("Quota used · %1 providers").arg(root.providers.length);
                    }
                    color: Colours.palette.m3onSurfaceVariant
                    font: Tokens.font.body.small
                    elide: Text.ElideRight
                }
            }

            IconButton {
                isRound: true
                type: IconButton.Tonal
                icon: "refresh"
                disabled: refresh.running
                onClicked: refresh.running = true
            }
        }

        Flickable {
            id: viewport

            Layout.fillWidth: true
            visible: root.providers.length > 0
            implicitHeight: Math.min(contentHeight, Math.max(42, root.availableHeight - header.implicitHeight - layout.spacing - 2 * layout.anchors.margins))
            contentWidth: width
            contentHeight: rows.implicitHeight
            interactive: contentHeight > height
            boundsBehavior: Flickable.StopAtBounds
            clip: interactive
            StyledScrollBar.vertical: StyledScrollBar {
                flickable: viewport
            }

            Column {
                id: rows

                width: viewport.width
                spacing: Tokens.spacing.medium

                Repeater {
                    model: root.providers

                    delegate: ProviderRow {
                        width: rows.width
                    }
                }
            }
        }
    }

    component Label: Text {
        renderType: Text.NativeRendering
        textFormat: Text.PlainText
        font.family: Tokens.font.body.small.family
        font.pixelSize: 12
        font.hintingPreference: Font.PreferVerticalHinting
        color: Colours.palette.m3onSurface
        elide: Text.ElideRight
    }

    component ProviderRow: Item {
        id: row

        required property var modelData
        readonly property bool expandable: modelData.secondary.length > 0
        readonly property bool expanded: expandable && root.expandedId === modelData.id

        implicitHeight: meters.implicitHeight

        Row {
            height: 27
            spacing: 8

            Image {
                id: logo

                anchors.verticalCenter: parent.verticalCenter
                width: 18
                height: 18
                sourceSize: Qt.size(24, 24)
                fillMode: Image.PreserveAspectFit
                source: logos.forAgent(row.modelData.id)
                visible: status === Image.Ready
            }

            MaterialIcon {
                anchors.verticalCenter: parent.verticalCenter
                visible: !logo.visible
                text: "smart_toy"
                fontStyle: Tokens.font.icon.small
            }

            Column {
                anchors.verticalCenter: parent.verticalCenter

                Row {
                    spacing: 2

                    Label {
                        anchors.verticalCenter: parent.verticalCenter
                        width: Math.min(implicitWidth, Math.max(0, meters.x - 32 - (row.expandable ? 24 : 0)))
                        text: row.modelData.name
                        font.pixelSize: 15
                        font.weight: Font.Medium
                    }

                    MaterialIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: row.expandable
                        text: row.expanded ? "expand_less" : "expand_more"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.small
                    }
                }

                Label {
                    visible: row.modelData.stale
                    text: Tr.tr("Cached")
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }

        GridLayout {
            id: meters

            x: Math.min(114, Math.round(row.width / 3))
            width: row.width - x
            columns: 2
            uniformCellWidths: true
            columnSpacing: Tokens.spacing.medium
            rowSpacing: Tokens.spacing.small

            Repeater {
                id: parentMeters

                model: row.expanded ? row.modelData.primary.concat(row.modelData.secondary) : row.modelData.primary

                delegate: Meter {
                    required property int index

                    Layout.fillWidth: true
                    Layout.columnSpan: index === parentMeters.count - 1 && index % 2 === 0 ? 2 : 1
                    stale: row.modelData.stale
                }
            }
        }

        MouseArea {
            anchors.fill: parent
            enabled: row.expandable
            cursorShape: Qt.PointingHandCursor
            onClicked: root.expandedId = row.expanded ? "" : row.modelData.id
        }
    }

    component Meter: Item {
        id: meter

        required property var modelData
        required property bool stale
        readonly property real fraction: modelData.percent
        readonly property color accent: {
            if (stale)
                return Colours.palette.m3outline;
            if (fraction >= 0.9)
                return "#ef4444";
            if (fraction >= 0.75)
                return "#f59e0b";
            return fraction >= 0.60 ? "#4f75ff" : "#10b981";
        }
        implicitHeight: 27

        RowLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 5

            Label {
                Layout.maximumWidth: Math.max(0, meter.width - value.implicitWidth - reset.implicitWidth - 12)
                text: meter.modelData.label
                color: Colours.palette.m3onSurfaceVariant
            }

            Label {
                id: value

                Layout.fillWidth: true
                Layout.minimumWidth: implicitWidth
                text: {
                    if (meter.fraction > 0 && meter.fraction < 0.01)
                        return "<1%";
                    if (meter.fraction > 0.99 && meter.fraction < 1)
                        return ">99%";
                    return Math.round(meter.fraction * 100) + "%";
                }
                font.weight: Font.Medium
                font.pixelSize: 13
            }

            Label {
                id: reset

                Layout.minimumWidth: implicitWidth
                visible: text !== ""
                leftPadding: 14
                text: root.resetIn(meter.modelData.resetsAt)
                color: Colours.palette.m3onSurfaceVariant

                MaterialIcon {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "schedule"
                    fontStyle: Tokens.font.icon.size(9).build()
                    color: Colours.palette.m3onSurfaceVariant
                }
            }
        }

        Rectangle {
            anchors.bottom: parent.bottom
            width: parent.width
            height: 4
            radius: height / 2
            color: Qt.alpha(Colours.palette.m3onSurface, 0.12)

            Rectangle {
                height: parent.height
                width: meter.fraction * parent.width
                radius: parent.radius
                color: meter.accent
            }
        }
    }

    function resetIn(iso: string): string {
        if (!iso)
            return "";
        // Re-evaluate with the shell's existing minute signal.
        void Time.minutes;
        const minutes = Math.ceil((Date.parse(iso) - Date.now()) / 60000);
        if (!Number.isFinite(minutes) || minutes <= 0)
            return "";
        if (minutes < 60)
            return minutes + "m";
        if (minutes < 2880)
            return Math.floor(minutes / 60) + "h";
        return Math.floor(minutes / 1440) + "d";
    }
}
