import QtQuick
import Quickshell

FloatingWindow {
    property var targetScreen: null
    color: "#0d1117"

    Loader {
        anchors.fill: parent
        source: Qt.resolvedUrl("ThemeSurface.qml")
    }
}
