pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Caelestia.Config
import qs.components
import qs.services

Item {
    id: root

    required property ShellScreen screen
    required property ScreenState screenState
    required property bool sidebarOrSessionVisible

    property bool hovered
    readonly property Brightness.Monitor monitor: Brightness.getMonitorForScreen(root.screen)
    readonly property bool shouldBeActive: screenState.osd && Config.osd.enabled && !(screenState.utilities && Config.utilities.enabled)
    property real offsetScale: shouldBeActive ? 0 : 1
    property real sidebarOffset: sidebarOrSessionVisible ? 12 : 0

    function show(): void {
        screenState.osd = true;
        timer.restart();
    }

    visible: offsetScale < 1
    anchors.rightMargin: (-implicitWidth - 5 - sidebarOffset) * offsetScale
    implicitWidth: content.implicitWidth
    implicitHeight: content.implicitHeight
    opacity: 1 - offsetScale

    Behavior on offsetScale {
        Anim {}
    }

    Connections {
        function onMutedChanged(): void {
            if (Audio.sink?.ready)
                root.show();
        }

        function onVolumeChanged(): void {
            if (Audio.sink?.ready)
                root.show();
        }

        function onSourceMutedChanged(): void {
            if (root.Config.osd.enableMicrophone && Audio.source?.ready)
                root.show();
        }

        function onSourceVolumeChanged(): void {
            if (root.Config.osd.enableMicrophone && Audio.source?.ready)
                root.show();
        }

        target: Audio
        enabled: root.Config.osd.enabled
    }

    Connections {
        function onBrightnessAdjusted(): void {
            root.show();
        }

        target: root.monitor
        enabled: root.Config.osd.enabled && root.Config.osd.enableBrightness
    }

    Timer {
        id: timer

        interval: root.Config.osd.hideDelay
        onTriggered: {
            if (!root.hovered)
                root.screenState.osd = false;
        }
    }

    Loader {
        id: content

        anchors.verticalCenter: parent.verticalCenter
        anchors.left: parent.left

        asynchronous: true
        active: root.shouldBeActive || root.visible

        sourceComponent: Content {
            monitor: root.monitor
            screenState: root.screenState
            volume: Audio.volume
            muted: Audio.muted
            sourceVolume: Audio.sourceVolume
            sourceMuted: Audio.sourceMuted
            brightness: root.monitor?.brightness ?? 0
        }
    }
}
