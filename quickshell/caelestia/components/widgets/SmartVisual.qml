pragma ComponentBehavior: Bound

import QtQuick

// Lightweight visual renderer: uses native Qt Image for static pictures and only
// dynamically loads Caelestia.Multimedia (QtMultimedia/FFmpeg) for video/GIF paths.
Item {
    id: root

    property string source: ""
    property bool playing: true
    property int unloadDelay: 10000
    property bool animate: false
    property int fillMode: Image.PreserveAspectCrop
    property bool mipmap: false
    property size sourceSize: Qt.size(0, 0)

    readonly property bool isVideo: /\.(mp4|mkv|webm|mov|avi|m4v|ogv|gif)(\?.*)?$/i.test(source)
    readonly property string imageSource: {
        if (!source)
            return "";
        if (source.includes("://"))
            return source;
        return source.startsWith("/") ? `file://${source}` : source;
    }
    readonly property bool ready: isVideo ? (videoLoader.item?.ready ?? false) : staticImage.status === Image.Ready

    Image {
        id: staticImage

        anchors.fill: parent
        visible: !root.isVideo && root.source !== ""
        source: root.isVideo ? "" : root.imageSource
        fillMode: root.fillMode
        sourceSize: root.sourceSize
        asynchronous: true
        cache: false
        smooth: true
        mipmap: root.mipmap
    }

    Loader {
        id: videoLoader

        anchors.fill: parent
        active: root.isVideo && root.source !== ""
        source: active ? Qt.resolvedUrl("VideoVisual.qml") : ""

        onLoaded: syncProps()
        onActiveChanged: {
            if (active && item)
                syncProps();
        }

        function syncProps(): void {
            if (!item)
                return;
            item.source = root.source;
            item.playing = root.playing;
            item.unloadDelay = root.unloadDelay;
            item.animate = root.animate;
        }
    }

    onSourceChanged: videoLoader.syncProps()
    onPlayingChanged: videoLoader.syncProps()
    onUnloadDelayChanged: videoLoader.syncProps()
    onAnimateChanged: videoLoader.syncProps()
}
