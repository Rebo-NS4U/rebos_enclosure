pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.components
import qs.modules.services
import qs.modules.theme

Item {
    id: root

    signal activated()

    visible: Battery.available
    implicitWidth: visible ? Styling.spacing(24) : 0
    implicitHeight: Styling.spacing(30)

    Accessible.role: Accessible.Button
    Accessible.name: "Battery and power"
    Accessible.onPressAction: root.activated()

    Rectangle {
        anchors.centerIn: parent
        width: Styling.spacing(18)
        height: Styling.spacing(5)
        radius: height / 2
        color: Qt.alpha(BarAppearance.foregroundColor, pointer.containsMouse ? 0.28 : 0.18)

        Rectangle {
            height: parent.height
            width: parent.width * Math.max(0, Math.min(1, Battery.percentage / 100))
            radius: Math.min(width, height) / 2
            color: BarAppearance.foregroundColor
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.activated()
    }

    StyledToolTip {
        show: pointer.containsMouse
        tooltipText: "Battery and power"
    }
}
