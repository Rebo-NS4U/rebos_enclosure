pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import qs.modules.services
import QtQuick.Layouts
import qs.modules.theme
import qs.modules.components
import qs.modules.widgets.dashboard.widgets.calendar
import qs.config

Item {
    id: root

    implicitWidth: Styling.spacing(440)
    implicitHeight: mainCol.implicitHeight + Styling.spacing(36)

    signal backRequested()

    property date now: new Date()

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.now = new Date()
    }

    ColumnLayout {
        id: mainCol
        anchors.fill: parent
        anchors.margins: Styling.spacing(18)
        spacing: Styling.spacing(14)

        // ═══════════════════════════════════════════════════════════════
        // HEADER: Back button + Title
        // ═══════════════════════════════════════════════════════════════
        RowLayout {
            Layout.fillWidth: true
            spacing: Styling.spacing(8)

            IslandBackButton {
                onClicked: root.backRequested()
            }

            Text {
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferFullHinting
                text: "Calendar"
                font.family: Config.theme.font
                font.pixelSize: Styling.fontSize(3)
                font.bold: true
                color: Colors.overBackground
            }

            Item { Layout.fillWidth: true }
            StyledText {
                visible: WeatherService.dataAvailable
                text: Math.round(WeatherService.currentTemp) + "°" + Config.weather.unit
            }
        }

        Separator { Layout.fillWidth: true; implicitHeight: 1 }

        // ═══════════════════════════════════════════════════════════════
        // CLOCK CARD: One clean clock on top of the calendar
        // ═══════════════════════════════════════════════════════════════
        StyledRect {
            id: clockCard
            Layout.fillWidth: true
            implicitHeight: 60
            radius: Styling.radius(2)
            variant: "internalbg"
            clip: true

            RowLayout {
                id: clockCol
                anchors.centerIn: parent

                ClockText {
                    id: clockText
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferFullHinting
                    clockValue: Qt.formatTime(root.now, Config.bar?.use12hFormat ? "hh:mm:ss ap" : "hh:mm:ss")
                    font.family: Styling.shellStyle === "glyph" ? Styling.displayFont : Config.theme.monoFont
                    font.pixelSize: Styling.fontSize(10)
                    font.bold: true
                    color: Colors.overBackground
                }
            }
        }

        // ═══════════════════════════════════════════════════════════════
        // CALENDAR: Reused standard calendar component
        // ═══════════════════════════════════════════════════════════════
        Calendar {
            Layout.fillWidth: true
            Layout.preferredHeight: 265
        }
        RowLayout {
            Layout.fillWidth: true
            TextField {
                id: titleField
                Layout.fillWidth: true
                placeholderText: "Event title"
            }
            TextField {
                id: dateField
                Accessible.name: "Local date and time"
                text: Qt.formatDateTime(new Date(Date.now() + 3600000), "yyyy-MM-dd HH:mm")
                readonly property date selected: Date.fromLocaleString(Qt.locale("C"), text, "yyyy-MM-dd HH:mm")
            }
            ThemeButton {
                text: "Add"
                enabled: StateService.initialized && titleField.text.trim() && dateField.selected > root.now
                onClicked: if (CalendarAgenda.add(titleField.text, dateField.selected)) titleField.clear()
            }
        }
        ListView {
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(count, 3) * 40
            clip: true
            model: CalendarAgenda.events
            delegate: RowLayout {
                required property var modelData
                required property int index
                width: ListView.view.width
                height: 40
                StyledText {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: Qt.formatDateTime(new Date(modelData.time), "MMM d HH:mm") + "  " + modelData.title
                }
                ThemeButton {
                    text: "Remove"
                    onClicked: CalendarAgenda.save(CalendarAgenda.events.filter((_, i) => i !== index))
                }
            }
        }
    }
}
