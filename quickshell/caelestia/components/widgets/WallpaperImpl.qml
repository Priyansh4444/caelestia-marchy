import QtQuick
import Caelestia
import Caelestia.Config
import Caelestia.Shaders
import Caelestia.State
import qs.services

Item {
    id: root

    readonly property transitionShader shader: {
        CUtils.dependency(Config.background.wallpaperTransition);
        let transition = CUtils.enumToString(Config.background, "wallpaperTransition");
        if (!transition)
            return Shaders.crossfade;

        transition = transition[0].toLowerCase() + transition.slice(1);
        return Shaders[transition] ?? Shaders.crossfade;
    }

    property string source: Wallpapers.current
    property bool playing: true
    property bool transitioning: false
    property ShaderEffectSource currentCapture: capture1
    property real transitionProgress: 1

    onSourceChanged: {
        // The first wallpaper has no previous frame to capture.
        if (!transitioning && !live.source) {
            live.source = source;
            return;
        }

        transitionAnim.stop();
        transitioning = true;

        if (transitionProgress < 1) {
            currentCapture = currentCapture === capture1 ? capture2 : capture1;
            currentCapture.sourceItem = transition;
        } else {
            currentCapture.sourceItem = live;
        }

        currentCapture.visible = true;
        currentCapture.scheduleUpdate();
    }

    Component.onCompleted: live.source = source

    NumberAnimation on transitionProgress {
        id: transitionAnim

        running: false
        duration: root.shader.duration * Tokens.anim.durations.scale
        easing: root.shader.easing
        to: 1
        onFinished: {
            root.transitioning = false;
            capture1.sourceItem = null;
            capture2.sourceItem = null;
        }
    }

    ShaderEffectSource {
        id: capture1

        anchors.fill: parent
        live: false
        visible: false

        onScheduledUpdateCompleted: {
            visible = false;
            transition.from = this;
            root.transitionProgress = 0;
            live.source = root.source;
            if (live.ready)
                transitionAnim.start();
        }
    }

    ShaderEffectSource {
        id: capture2

        anchors.fill: parent
        live: false
        visible: false

        onScheduledUpdateCompleted: {
            visible = false;
            transition.from = this;
            root.transitionProgress = 0;
            live.source = root.source;
            if (live.ready)
                transitionAnim.start();
        }
    }

    SmartVisual {
        id: live

        anchors.fill: parent
        playing: PersistentState.wallpaperPlaying && root.playing
        unloadDelay: 10000
        animate: false
        layer.enabled: root.transitioning

        onReadyChanged: {
            if (ready && source === root.source && root.transitioning)
                transitionAnim.start();
        }
    }

    ShaderEffect {
        id: transition

        property Item from
        property Item to: live
        property real progress: root.transitionProgress

        anchors.fill: parent
        visible: root.transitionProgress < 1
        vertexShader: Shaders.passthrough
        fragmentShader: root.shader.url
    }
}
