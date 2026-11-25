pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.components
import qs.modules.theme

Item {
    id: root

    implicitWidth: Styling.spacing(920)
    implicitHeight: viewport.y + viewport.contentHeight

    signal backRequested()

    RowLayout {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Styling.spacing(18)
        spacing: Styling.spacing(12)

        IslandBackButton {
            onClicked: root.backRequested()
        }

        StyledText {
            Layout.fillWidth: true
            text: "Controls"
            font.pixelSize: Styling.fontSize(3)
            font.bold: true
            Accessible.role: Accessible.Heading
        }
    }

    FocusFlickable {
        id: viewport
        objectName: "controls-page-viewport"
        anchors.top: header.bottom
        anchors.topMargin: Styling.spacing(12)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        contentWidth: width
        contentHeight: sections.implicitHeight + Styling.spacing(18)
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        clip: true
        ScrollBar.vertical: ScrollBar {}

        GridLayout {
            id: sections
            x: Styling.spacing(18)
            width: viewport.width - 2 * x
            columns: width >= Styling.spacing(760) ? 2 : 1
            columnSpacing: Styling.spacing(12)
            rowSpacing: Styling.spacing(12)
            readonly property int headingInset: Styling.spacing(18)

            StyledRect {
                objectName: "controls-sound"
                Layout.fillWidth: true
                Layout.fillHeight: sections.columns === 2
                Layout.preferredWidth: 1
                implicitHeight: sound.implicitHeight
                variant: "pane"

                IslandSoundPanel {
                    id: sound
                    anchors.fill: parent
                    embedded: true
                }
            }

            StyledRect {
                objectName: "controls-microphone"
                Layout.fillWidth: true
                Layout.fillHeight: sections.columns === 2
                Layout.preferredWidth: 1
                implicitHeight: microphone.implicitHeight
                variant: "pane"

                IslandMicPanel {
                    id: microphone
                    anchors.fill: parent
                    embedded: true
                }
            }

            StyledRect {
                objectName: "controls-battery"
                Layout.columnSpan: sections.columns
                Layout.fillWidth: true
                implicitHeight: batteryTitle.height + battery.implicitHeight + sections.headingInset
                variant: "pane"

                StyledText {
                    id: batteryTitle
                    x: sections.headingInset
                    y: sections.headingInset
                    text: "Battery & Power"
                    font.pixelSize: Styling.fontSize(3)
                    font.bold: true
                    Accessible.role: Accessible.Heading
                }

                IslandBatteryPanel {
                    id: battery
                    anchors.top: batteryTitle.bottom
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    embedded: true
                }
            }
        }
    }
}
