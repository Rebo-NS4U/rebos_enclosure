pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.modules.theme
import qs.modules.components
import qs.modules.services
import qs.config

Item {
    id: root

    implicitWidth: Styling.spacing(480)
    implicitHeight: mainColumn.implicitHeight + Styling.spacing(36)

    property bool embedded: false

    signal backRequested()

    function getBatteryColor(): color {
        if (!Battery.available) return Colors.overBackground;
        const pct = Battery.percentage;
        if (pct <= 20) return Colors.red;
        if (pct <= 50) return Colors.yellow;
        return Colors.green;
    }

    ColumnLayout {
        id: mainColumn
        anchors.fill: parent
        anchors.margins: Styling.spacing(18)
        spacing: Styling.spacing(12)

        // Header: Back button + Title + Live Status Pill
        RowLayout {
            visible: !root.embedded
            Layout.fillWidth: true
            spacing: Styling.spacing(8)

            IslandBackButton {
                onClicked: root.backRequested()
            }

            Text {
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferFullHinting
                text: "Battery & Power"
                font.family: Config.theme.font
                font.pixelSize: Styling.fontSize(3)
                font.bold: true
                color: Colors.overBackground
            }

            Item { Layout.fillWidth: true }

            // Battery health limit badge
            StyledRect {
                visible: Battery.available && Battery.chargeLimitActive
                implicitWidth: limitText.implicitWidth + 14
                implicitHeight: 22
                radius: Styling.radius(0)
                variant: "common"

                Text {
                    id: limitText
                    anchors.centerIn: parent
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferFullHinting
                    text: "LIMIT " + Battery.chargeLimit + "%"
                    font.family: Config.theme.monoFont
                    font.pixelSize: Styling.fontSize(-4)
                    font.bold: true
                    color: Colors.green
                }
            }

            // Live status badge
            StyledRect {
                implicitWidth: statusRow.implicitWidth + 14
                implicitHeight: 22
                radius: Styling.radius(0)
                variant: Battery.isCharging ? "primary" : "common"

                RowLayout {
                    id: statusRow
                    anchors.centerIn: parent
                    spacing: Styling.spacing(5)

                    Text {
                        renderType: Text.NativeRendering
                        font.hintingPreference: Font.PreferFullHinting
                        text: Battery.available
                            ? (Battery.isCharging ? "CHARGING" : (Battery.isPluggedIn ? "PLUGGED IN" : "ON BATTERY"))
                            : "AC POWER"
                        font.family: Config.theme.monoFont
                        font.pixelSize: Styling.fontSize(-4)
                        font.bold: true
                        color: Battery.isCharging ? Colors.overPrimary : Colors.overBackground
                    }
                }
            }
        }

        Separator { visible: !root.embedded; Layout.fillWidth: true; implicitHeight: 1 }

        // 1. Primary Battery Overview Card
        StyledRect {
            Layout.fillWidth: true
            Layout.preferredHeight: 90
            radius: Styling.radius(2)
            variant: "internalbg"

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 12
                spacing: Styling.spacing(8)

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Styling.spacing(12)

                    // Big Battery Icon
                    StyledRect {
                        implicitWidth: 44
                        implicitHeight: 44
                        radius: Styling.radius(0)
                        variant: "common"

                        Text {
                            anchors.centerIn: parent
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferFullHinting
                            text: Battery.available ? Battery.getBatteryIcon() : Icons.lightning
                            font.family: Icons.font
                            font.pixelSize: Styling.fontSize(8)
                            color: root.getBatteryColor()
                        }
                    }

                    // Percentage and Status Text
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Styling.spacing(2)

                        Text {
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferFullHinting
                            text: Battery.available ? Math.round(Battery.percentage) + "%" : "AC Power"
                            font.family: Config.theme.monoFont
                            font.pixelSize: Styling.fontSize(3)
                            font.bold: true
                            color: Colors.overBackground
                        }

                        Text {
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferFullHinting
                            text: {
                                if (!Battery.available) return "System is running on direct AC power";
                                if (Battery.isCharging) {
                                    if (Battery.chargeLimitActive)
                                        return Battery.timeToFull !== "" ? "Limit in " + Battery.timeToFull : "Charging to " + Battery.chargeLimit + "%";
                                    return Battery.timeToFull !== "" ? "Full in " + Battery.timeToFull : "Charging...";
                                }
                                if (Battery.isPluggedIn)
                                    return Battery.chargeLimitActive ? "Held at " + Battery.chargeLimit + "% limit" : "Fully charged";
                                return Battery.timeToEmpty !== "" ? Battery.timeToEmpty + " remaining" : "Estimating time remaining...";
                            }
                            font.family: Config.theme.font
                            font.pixelSize: Styling.fontSize(-2)
                            color: Colors.overSurfaceVariant
                        }
                    }
                }

                StandardProgressBar {
                    id: levelBar
                    visible: Battery.available
                    Layout.fillWidth: true
                    Layout.preferredHeight: 6
                    value: Battery.percentage / 100
                    activeColor: Battery.percentage <= 20 ? Colors.error : Colors.primary

                    // Marker at the firmware charge limit.
                    Rectangle {
                        visible: Battery.chargeLimitActive
                        x: parent.width * Battery.chargeLimit / 100 - width / 2
                        y: -2
                        width: 2
                        height: parent.height + 4
                        radius: 1
                        color: Colors.overBackground
                    }
                }
            }
        }

        // 2. Power Profile Selector Card
        StyledRect {
            Layout.fillWidth: true
            Layout.preferredHeight: 80
            radius: Styling.radius(2)
            variant: "internalbg"

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: 10
                spacing: Styling.spacing(8)

                Text {
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferFullHinting
                    text: "Power profile"
                    font.family: Config.theme.monoFont
                    font.pixelSize: Styling.fontSize(-3)
                    font.bold: true
                    color: Colors.overSurfaceVariant
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: Styling.spacing(8)

                    // 1. Power Saver
                    ThemeButton {
                        Layout.fillWidth: true
                        enabled: PowerProfile.availableProfiles.indexOf("power-saver") !== -1
                        emphasized: PowerProfile.currentProfile === "power-saver"
                        glyph: Icons.powerSave
                        text: "Power Saver"
                        onClicked: PowerProfile.setProfile("power-saver")
                    }

                    // 2. Balanced
                    ThemeButton {
                        Layout.fillWidth: true
                        enabled: PowerProfile.availableProfiles.indexOf("balanced") !== -1
                        emphasized: PowerProfile.currentProfile === "balanced"
                        glyph: Icons.balanced
                        text: "Balanced"
                        onClicked: PowerProfile.setProfile("balanced")
                    }

                    // 3. Performance
                    ThemeButton {
                        Layout.fillWidth: true
                        enabled: PowerProfile.availableProfiles.indexOf("performance") !== -1
                        emphasized: PowerProfile.currentProfile === "performance"
                        glyph: Icons.performance
                        text: "Performance"
                        onClicked: PowerProfile.setProfile("performance")
                    }
                }
            }
        }
    }
}
