import QtQuick
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.theme

// Compact DeepSeek account balance readout for the collapsed island bar.
Item {
    id: root
    objectName: "deepseek-balance"
    Layout.alignment: Qt.AlignVCenter
    visible: DeepSeekBalance.hasValue
    implicitWidth: label.implicitWidth
    implicitHeight: label.implicitHeight

    StyledText {
        id: label
        objectName: "deepseek-balance-text"
        anchors.centerIn: parent
        text: DeepSeekBalance.summary
        font.family: Config.theme.monoFont
        font.pixelSize: Styling.fontSize(-2)
        font.bold: true
        color: BarAppearance.foregroundColor
        opacity: DeepSeekBalance.loading ? 0.65 : 1.0

        Behavior on opacity {
            enabled: Config.animDuration > 0
            NumberAnimation { duration: Motion.feedback }
        }
    }

    MouseArea {
        id: mouse
        anchors.fill: parent
        anchors.margins: -Styling.fontSize(-3)
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: DeepSeekBalance.refresh()
    }

    StyledToolTip {
        show: mouse.containsMouse
        tooltipText: DeepSeekBalance.tooltipTitle
        description: DeepSeekBalance.tooltipDescription
    }
}
