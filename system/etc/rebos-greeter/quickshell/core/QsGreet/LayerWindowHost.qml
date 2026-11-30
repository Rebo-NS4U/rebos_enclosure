import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    required property var targetScreen
    screen: targetScreen
    color: "#0d1117"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.exclusionMode: ExclusionMode.Ignore

    anchors {
        top: true
        bottom: true
        left: true
        right: true
    }

    Loader {
        anchors.fill: parent
        source: Qt.resolvedUrl("ThemeSurface.qml")
    }
}
