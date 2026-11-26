pragma ComponentBehavior: Bound

import QtQuick
import qs.modules.components
import qs.modules.services
import qs.modules.theme

Row {
    id: root

    property real buttonHeight: Styling.spacing(30)

    signal openPanel(string mode)

    component NetworkButton: Item {
        id: button

        required property string glyph
        required property string label
        required property string panel
        property real glyphSize: 17

        width: Styling.spacing(24)
        height: root.buttonHeight

        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: root.openPanel(panel)

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(BarAppearance.activeColor, 0.12)
            visible: pointer.containsMouse
        }

        BarSymbol {
            anchors.centerIn: parent
            size: Styling.spacing(button.glyphSize)
            symbol: button.glyph
        }

        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.openPanel(button.panel)
        }

        StyledToolTip {
            show: pointer.containsMouse
            tooltipText: button.label
        }
    }

    NetworkButton {
        objectName: "bar-wifi"
        panel: "wifi"
        glyphSize: 19
        label: NetworkService.wifiConnected ? "Wi-Fi connected" : "Wi-Fi disconnected"
        glyph: NetworkService.wifiConnected
            ? NetworkService.wifiIconForStrength(Math.max(1, NetworkService.networkStrength))
            : Icons.wifiOff
    }

    NetworkButton {
        objectName: "bar-bluetooth"
        panel: "bluetooth"
        label: !BluetoothService.enabled ? "Bluetooth off"
            : BluetoothService.connected ? "Bluetooth connected" : "Bluetooth on"
        glyph: !BluetoothService.enabled ? Icons.bluetoothOff
            : BluetoothService.connected ? Icons.bluetoothConnected : Icons.bluetooth
    }
}
