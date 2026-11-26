import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.theme

// Claude + OpenCode and OpenCode: shows which OpenCode mode and model are
// doing the work while the session model plans and reviews.
Button {
    id: root
    objectName: "assistantOpenCodeMode"

    readonly property var session: Ai.activeSession
    readonly property bool running: session.openCodeActiveMode !== ""

    implicitHeight: 34
    leftPadding: 10
    rightPadding: 10
    Accessible.name: "OpenCode mode " + session.openCodeModeText + ", " + session.openCodeModeState + ". Click for usage details."

    background: StyledRect {
        variant: root.hovered || root.visualFocus ? "focus" : "internalbg"
        radius: Styling.radius(8)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.primary, root.running ? 0.55 : 0.22)
    }

    contentItem: RowLayout {
        spacing: 6
        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 7
            implicitHeight: 7
            radius: 3.5
            color: root.running ? Colors.primary : Colors.outline
            opacity: root.running ? 1 : 0.6
            SequentialAnimation on opacity {
                running: root.running
                loops: Animation.Infinite
                NumberAnimation { to: 0.35; duration: 700 }
                NumberAnimation { to: 1; duration: 700 }
            }
        }
        StyledText {
            text: "OpenCode"
            color: Colors.outline
            font.pixelSize: Styling.fontSize(-2)
        }
        StyledText {
            Layout.fillWidth: true
            text: root.session.openCodeModeText
            color: Colors.overSurface
            font.pixelSize: Styling.fontSize(-2)
            font.weight: Font.DemiBold
            elide: Text.ElideRight
        }
        StyledText {
            text: root.session.openCodeModeState
            color: root.running ? Colors.primary : Colors.outline
            font.pixelSize: Styling.fontSize(-3)
        }
    }

    onClicked: session.refreshPlanUsage(true)

    StyledToolTip {
        show: root.hovered
        tooltipText: "OpenCode mode: " + root.session.openCodeModeText
        description: (root.session.openCodeRoutesText || "Mode models load with the usage check.")
            + "\n" + (root.session.isClaudeOpenCode ? "Claude" : "The session model")
            + " picks the mode for each task. Click for detailed usage."
    }
}
