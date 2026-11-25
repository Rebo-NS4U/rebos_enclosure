pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.bar
import qs.modules.components
import qs.modules.theme

AbstractButton {
    id: glance
    required property string symbol
    required property color accent
    implicitWidth: contentItem.implicitWidth + Styling.spacing(14)
    implicitHeight: Styling.spacing(26)
    hoverEnabled: true
    leftPadding: Styling.spacing(7)
    rightPadding: leftPadding
    background: Rectangle {
        radius: height / 2
        color: Qt.alpha(glance.accent, glance.hovered || glance.visualFocus ? 0.25 : 0.12)
    }
    contentItem: RowLayout {
        spacing: Styling.spacing(4)
        BarSymbol { symbol: glance.symbol; size: Styling.fontSize(-1); color: glance.accent }
        StyledText {
            text: glance.text
            font.family: Config.theme.monoFont
            font.pixelSize: Styling.fontSize(-2)
            color: BarAppearance.foregroundColor
        }
    }
}
