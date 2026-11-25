import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.theme

Button {
    id: root
    objectName: "assistantDeepSeekBalance"

    readonly property string valueText: DeepSeekBalance.hasValue
        ? DeepSeekBalance.summary
        : DeepSeekBalance.loading ? "…" : "unavailable"
    text: valueText

    implicitHeight: 34
    leftPadding: 10
    rightPadding: 10
    opacity: DeepSeekBalance.loading ? 0.7 : 1.0
    Accessible.name: "DeepSeek balance " + valueText + ". Click to refresh."

    background: StyledRect {
        variant: root.hovered || root.visualFocus ? "focus" : "internalbg"
        radius: Styling.radius(8)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.primary, DeepSeekBalance.failed ? 0.55 : 0.22)
    }

    contentItem: RowLayout {
        spacing: 5
        StyledText {
            text: "Balance"
            color: Colors.outline
            font.pixelSize: Styling.fontSize(-2)
        }
        StyledText {
            text: root.valueText
            color: DeepSeekBalance.failed && !DeepSeekBalance.hasValue ? Colors.error : Colors.overSurface
            font.pixelSize: Styling.fontSize(-2)
            font.weight: Font.DemiBold
        }
    }

    onClicked: DeepSeekBalance.refresh()

    StyledToolTip {
        show: root.hovered
        tooltipText: DeepSeekBalance.tooltipTitle
        description: DeepSeekBalance.tooltipDescription
    }
}
