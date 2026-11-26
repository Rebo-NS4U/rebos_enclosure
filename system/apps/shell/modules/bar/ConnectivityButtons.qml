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
        property real targetInkHeight: Styling.spacing(15)

        width: Styling.spacing(24)
        height: root.buttonHeight

        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: root.openPanel(panel)

        // Measure each glyph's ink box at a fixed reference size so Wi-Fi and
        // Bluetooth icons share one visual height instead of following the
        // font's per-glyph outline size.
        FontMetrics {
            id: iconMetrics
            font.family: Icons.barIconFont
            font.pixelSize: 100
        }

        readonly property rect inkBox: iconMetrics.tightBoundingRect(button.glyph)
        readonly property real inkHeight: Math.max(1, inkBox.height)
        readonly property real iconSize: Math.min(root.buttonHeight, 100 * button.targetInkHeight / inkHeight)

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: Qt.alpha(BarAppearance.activeColor, 0.12)
            visible: pointer.containsMouse
        }

        BarSymbol {
            anchors.centerIn: parent
            size: button.iconSize
            symbol: button.glyph
            fontFamily: Icons.barIconFont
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
        label: NetworkService.wifiConnected ? "Wi-Fi connected" : "Wi-Fi disconnected"
        glyph: NetworkService.wifiConnected
            ? (NetworkService.networkStrength > 80 ? Icons.barWifiHigh
             : NetworkService.networkStrength > 55 ? Icons.barWifiMedium
             : NetworkService.networkStrength > 30 ? Icons.barWifiLow
             : Icons.barWifiNone)
            : Icons.barWifiOff
    }

    NetworkButton {
        objectName: "bar-bluetooth"
        panel: "bluetooth"
        label: !BluetoothService.enabled ? "Bluetooth off"
            : BluetoothService.connected ? "Bluetooth connected" : "Bluetooth on"
        glyph: !BluetoothService.enabled ? Icons.barBluetoothOff
            : BluetoothService.connected ? Icons.barBluetoothConnected : Icons.barBluetooth
    }
}
