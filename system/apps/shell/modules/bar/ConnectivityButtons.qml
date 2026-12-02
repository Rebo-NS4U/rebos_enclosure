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
        // Glyph used to size the whole icon family, so state changes (signal
        // level, connected, off) keep their natural proportions.
        required property string referenceGlyph
        required property string panel
        property real targetInkHeight: Styling.spacing(14)

        width: Styling.spacing(24)
        height: root.buttonHeight

        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: root.openPanel(panel)

        // Measure the family's reference glyph at a fixed size so Wi-Fi and
        // Bluetooth share one visual height without stretching small glyphs.
        FontMetrics {
            id: iconMetrics
            font.family: Icons.font
            font.pixelSize: 100
        }

        readonly property rect inkBox: iconMetrics.tightBoundingRect(button.referenceGlyph)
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
            fontFamily: Icons.font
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
        referenceGlyph: Icons.wifiHigh
        label: !NetworkService.wifiEnabled ? "Wi-Fi off"
            : NetworkService.wifiConnected ? "Wi-Fi connected" : "Wi-Fi disconnected"
        glyph: !NetworkService.wifiEnabled ? Icons.wifiOff
            : !NetworkService.wifiConnected ? Icons.wifiX
            : NetworkService.networkStrength > 66 ? Icons.wifiHigh
            : NetworkService.networkStrength > 33 ? Icons.wifiMedium
            : Icons.wifiLow
    }

    NetworkButton {
        objectName: "bar-bluetooth"
        panel: "bluetooth"
        referenceGlyph: Icons.bluetooth
        label: !BluetoothService.enabled ? "Bluetooth off"
            : BluetoothService.connected ? "Bluetooth connected" : "Bluetooth on"
        glyph: !BluetoothService.enabled ? Icons.bluetoothOff
            : BluetoothService.connected ? Icons.bluetoothConnected : Icons.bluetooth
    }
}
