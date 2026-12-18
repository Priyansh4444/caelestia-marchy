import QtQuick
import Caelestia.Multimedia

// Loaded dynamically by SmartVisual.qml only for video/animated wallpapers so
// QtMultimedia + FFmpeg are not initialized on static-image setups.
Visual {
    anchors.fill: parent
}
