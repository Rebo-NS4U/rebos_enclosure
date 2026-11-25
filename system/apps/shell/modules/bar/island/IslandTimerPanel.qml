pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.components
import qs.modules.theme
import qs.modules.services

Item {
    id: root
    signal backRequested()
    implicitWidth: Styling.spacing(420)
    implicitHeight: form.implicitHeight + 32
    ColumnLayout {
        id: form
        anchors.fill: parent
        anchors.margins: 16
        RowLayout {
            IslandBackButton { onClicked: root.backRequested() }
            StyledText { text: "Timers"; font.bold: true }
        }
        RowLayout {
            SpinBox {
                id: minutes
                Accessible.name: "Duration in minutes"
                from: 1
                to: 1440
                value: 5
                editable: true
            }
            StyledText { text: "min" }
            ThemeButton { text: "Start"; onClicked: IslandTimers.start(minutes.value) }
        }
        ListView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            implicitHeight: Math.min(count, 5) * 48
            clip: true
            model: IslandTimers.entries
            delegate: RowLayout {
                required property var modelData
                width: ListView.view.width
                height: 48
                StyledText { text: modelData.minutes + " min"; Layout.fillWidth: true }
                StyledText { text: IslandTimers.remaining(modelData.end) }
                ThemeButton {
                    text: "Cancel"
                    onClicked: IslandTimers.cancel(modelData.id)
                }
            }
        }
    }
}
