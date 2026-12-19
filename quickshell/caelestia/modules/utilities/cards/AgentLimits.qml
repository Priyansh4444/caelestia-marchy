pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Caelestia.Config
import Caelestia.I18n
import Caelestia.Models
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
    property bool showLeft: true
    readonly property real gap: Tokens.spacing.medium
    readonly property real nameWidth: Math.min(130, Math.round(layout.width * 0.38))
    readonly property real meterWidth: Math.max(0, (layout.width - nameWidth - 2 * gap) / 2)

    implicitHeight: nonAnimHeight
    radius: Tokens.rounding.large
    color: Colours.tPalette.m3surfaceContainer
    clip: true

    // The Utilities loader owns these readers. Closing the drawer releases every watch.
    Instantiator {
        id: readers

        model: FileSystemModel {
            path: root.stateDir + "/omarchy/agents/usage"
            filter: FileSystemModel.Files
            nameFilters: ["*.json"]
            watchChanges: true
        }

        delegate: FileView {
            required property FileSystemEntry modelData
            // The model releases a removed entry before its delegate is destroyed.
            readonly property string agentId: modelData?.name.slice(0, -5) ?? ""
            readonly property bool included: agentId !== "" && Usage.isVisible(agentId)
            // Omitted files are complete immediately, so they never block collect().
            readonly property var record: included ? loadedRecord : null
            property var loadedRecord

            path: included ? (modelData?.path ?? "") : ""
            printErrors: false
            // An atomic replacement can populate an empty collector without changing the folder model.
            watchChanges: included
            onFileChanged: reload()
            onLoaded: {
                loadedRecord = Usage.parse(agentId, text());
                Qt.callLater(root.collect);
            }
            onLoadFailed: {
                loadedRecord = null;
                Qt.callLater(root.collect);
            }
        }

        // Cached reads can finish before the delegate is in objectAt().
        onObjectAdded: Qt.callLater(root.collect)
        onObjectRemoved: Qt.callLater(root.collect)
        Component.onCompleted: Qt.callLater(root.collect)
    }

    function collect(): void {
        const next = [];
        for (let i = 0; i < readers.count; ++i) {
            const record = readers.objectAt(i)?.record;
            // Publish one complete snapshot once every file has loaded or failed.
            if (record === undefined)
                return;
            if (record)
                next.push(record);
        }
        next.sort(Usage.compare);
        if (JSON.stringify(next) !== JSON.stringify(providers))
            providers = next;
    }

    FileSystemModel {
        id: logos

        path: root.assets
        filter: FileSystemModel.Files
        nameFilters: ["*.svg"]
        watchChanges: false

        function forAgent(id: string): url {
            const light = Colours.light && entries.find(entry => entry.name === id + "-light.svg");
            const logo = light || entries.find(entry => entry.name === id + ".svg");
            return logo ? "file://" + logo.path : "";
        }
    }

    Process {
        id: refresh

        command: Usage.refreshCommand()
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
        spacing: Tokens.spacing.small

        RowLayout {
            id: header

            Layout.fillWidth: true
            spacing: Tokens.spacing.medium

            StyledRect {
                implicitWidth: 36
                implicitHeight: 36
                radius: Tokens.rounding.full
                color: Colours.palette.m3secondaryContainer

                MaterialIcon {
                    anchors.centerIn: parent
                    text: "monitoring"
                    color: Colours.palette.m3onSecondaryContainer
                    fontStyle: Tokens.font.icon.medium
                }
            }

            StyledText {
                Layout.fillWidth: true
                text: refresh.running ? Tr.tr("Refreshing…") : Tr.tr("Agent limits")
                font: Tokens.font.body.medium
                elide: Text.ElideRight
            }

            Rectangle {
                visible: root.providers.length > 0
                implicitWidth: choices.implicitWidth + 4
                implicitHeight: choices.implicitHeight + 4
                radius: height / 2
                color: Colours.palette.m3surfaceContainerHighest

                Row {
                    id: choices

                    anchors.centerIn: parent

                    ModeButton {
                        remaining: true
                    }
                    ModeButton {
                        remaining: false
                    }
                }
            }

            IconButton {
                implicitHeight: 34
                isRound: true
                type: IconButton.Text
                inactiveOnColour: Colours.palette.m3primary
                icon: "refresh"
                disabled: refresh.running
                onClicked: refresh.running = true
            }
        }

        Caption {
            Layout.fillWidth: true
            visible: !root.providers.length
            text: Tr.tr("Refresh to load limits")
        }

        Row {
            id: headings

            Layout.fillWidth: true
            visible: root.providers.length > 0
            spacing: root.gap

            Caption {
                width: root.nameWidth
                text: Tr.tr("Provider")
            }

            Caption {
                width: root.meterWidth
                horizontalAlignment: Text.AlignHCenter
                text: Tr.tr("5 hours")
            }

            Caption {
                width: root.meterWidth
                horizontalAlignment: Text.AlignHCenter
                text: Tr.tr("Weekly")
            }
        }

        Flickable {
            id: viewport

            Layout.fillWidth: true
            visible: root.providers.length > 0
            implicitHeight: Math.min(contentHeight, Math.max(42, root.availableHeight - header.implicitHeight - headings.implicitHeight - 2 * layout.spacing - 2 * layout.anchors.margins))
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
                spacing: Tokens.spacing.small

                Repeater {
                    model: root.providers

                    delegate: ProviderRow {
                        width: rows.width
                    }
                }
            }
        }
    }

    component Caption: Text {
        renderType: Text.NativeRendering
        textFormat: Text.PlainText
        font.family: Tokens.font.body.small.family
        font.pixelSize: 12
        font.hintingPreference: Font.PreferVerticalHinting
        color: Colours.palette.m3onSurfaceVariant
        elide: Text.ElideRight
    }

    component ModeButton: Rectangle {
        id: mode

        required property bool remaining
        readonly property bool selected: root.showLeft === remaining

        implicitWidth: Math.max(48, modeLabel.implicitWidth + 20)
        implicitHeight: 26
        radius: height / 2
        color: selected ? Colours.palette.m3secondaryContainer : hover.hovered ? Qt.alpha(Colours.palette.m3onSurface, 0.08) : "transparent"

        Caption {
            id: modeLabel

            anchors.centerIn: parent
            text: mode.remaining ? Tr.tr("Left") : Tr.tr("Used")
            font.weight: Font.Medium
            font.pixelSize: 13
            color: mode.selected ? Colours.palette.m3onSecondaryContainer : Colours.palette.m3onSurfaceVariant
        }

        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
        }

        TapHandler {
            onTapped: root.showLeft = mode.remaining
        }
    }

    component ProviderRow: Column {
        id: row

        required property var modelData
        readonly property var limits: Usage.columns(modelData)
        readonly property var extra: Usage.extras(modelData)
        readonly property bool expanded: root.expandedId === modelData.id
        readonly property bool more: extra.length > 0 || limits.some(limit => !!limit?.resetsAt)

        spacing: Tokens.spacing.small

        Rectangle {
            width: row.width
            height: 32
            radius: Tokens.rounding.small
            color: hovering.hovered && row.more ? Qt.alpha(Colours.palette.m3onSurface, 0.06) : "transparent"

            Row {
                anchors.verticalCenter: parent.verticalCenter
                spacing: root.gap

                RowLayout {
                    id: identity

                    width: root.nameWidth
                    height: 32
                    spacing: Tokens.spacing.small

                    Image {
                        id: logo

                        Layout.preferredWidth: 18
                        Layout.preferredHeight: 18
                        sourceSize: Qt.size(24, 24)
                        fillMode: Image.PreserveAspectFit
                        source: logos.forAgent(row.modelData.id)
                        visible: status === Image.Ready
                    }

                    MaterialIcon {
                        visible: !logo.visible
                        text: "smart_toy"
                        fontStyle: Tokens.font.icon.small
                    }

                    Column {
                        Layout.fillWidth: true

                        Caption {
                            width: parent.width
                            text: row.modelData.name
                            color: Colours.palette.m3onSurface
                            font.pixelSize: 15
                            font.weight: Font.Medium
                        }

                        Caption {
                            visible: row.modelData.stale
                            text: Tr.tr("Cached")
                        }
                    }

                    MaterialIcon {
                        visible: row.more
                        text: row.expanded ? "expand_less" : "expand_more"
                        color: Colours.palette.m3onSurfaceVariant
                        fontStyle: Tokens.font.icon.size(11).build()
                    }
                }

                Repeater {
                    model: row.limits
                    delegate: Meter {
                        required property var modelData
                        limit: modelData
                        stale: row.modelData.stale
                        width: root.meterWidth
                        y: (identity.height - height) / 2
                    }
                }
            }

            HoverHandler {
                id: hovering
                cursorShape: row.more ? Qt.PointingHandCursor : Qt.ArrowCursor
            }

            TapHandler {
                enabled: row.more
                onTapped: root.expandedId = row.expanded ? "" : row.modelData.id
            }
        }

        Loader {
            width: row.width
            active: row.expanded && row.more
            visible: active

            sourceComponent: Column {
                spacing: Tokens.spacing.small

                Row {
                    spacing: root.gap
                    visible: row.limits.some(limit => !!limit?.resetsAt)

                    Caption {
                        width: root.nameWidth
                        text: Tr.tr("Resets in")
                    }

                    Repeater {
                        model: row.limits
                        delegate: Caption {
                            required property var modelData
                            width: root.meterWidth
                            horizontalAlignment: Text.AlignHCenter
                            text: root.resetIn(modelData?.resetsAt ?? "") || "—"
                        }
                    }
                }

                Repeater {
                    model: row.extra
                    delegate: Row {
                        id: additional

                        required property var modelData
                        spacing: root.gap

                        Caption {
                            width: root.nameWidth
                            anchors.verticalCenter: parent.verticalCenter
                            text: additional.modelData.label
                        }
                        Meter {
                            width: root.meterWidth
                            limit: additional.modelData
                            stale: row.modelData.stale
                        }
                        Caption {
                            width: root.meterWidth
                            anchors.verticalCenter: parent.verticalCenter
                            horizontalAlignment: Text.AlignHCenter
                            text: root.resetIn(additional.modelData.resetsAt)
                        }
                    }
                }
            }
        }
    }

    component Meter: Item {
        id: meter

        required property var limit
        required property bool stale
        readonly property real used: limit?.percent ?? 0
        readonly property real fraction: root.showLeft ? 1 - used : used
        readonly property color accent: {
            if (stale)
                return Colours.palette.m3outline;
            if (used >= 0.90)
                return "#ef6666";
            if (used >= 0.75)
                return "#f59e0b";
            return used >= 0.60 ? "#648bff" : "#26c897";
        }

        implicitHeight: 28

        Caption {
            anchors.horizontalCenter: parent.horizontalCenter
            y: meter.limit ? 0 : (parent.height - height) / 2
            text: meter.limit ? Usage.percentText(meter.fraction) : "—"
            font.pixelSize: 14
            font.weight: Font.Medium
            color: !meter.limit || meter.stale ? Colours.palette.m3onSurfaceVariant : meter.used >= 0.90 ? Colours.palette.m3error : Colours.palette.m3onSurface
        }

        Item {
            id: track

            readonly property int count: 10
            readonly property real gap: 1.5
            readonly property real step: (width + gap) / count
            readonly property real filled: meter.fraction * count
            readonly property int whole: Math.floor(filled)
            readonly property color inactive: Qt.alpha(Colours.palette.m3onSurface, 0.14)

            visible: !!meter.limit
            anchors.bottom: parent.bottom
            width: parent.width
            height: 6

            Repeater {
                model: meter.limit ? track.count : 0

                Rectangle {
                    required property int index

                    x: index * track.step
                    width: track.step - track.gap
                    height: track.height
                    radius: 1.5
                    color: index < track.whole ? meter.accent : track.inactive
                }
            }

            // Only one segment can be partially filled.
            Rectangle {
                x: track.whole * track.step
                width: (track.filled - track.whole) * (track.step - track.gap)
                height: track.height
                radius: 1.5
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
