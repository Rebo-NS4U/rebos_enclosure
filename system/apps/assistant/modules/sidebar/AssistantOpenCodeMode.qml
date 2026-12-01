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
    readonly property bool selected: session.usesOpenCodeModes && session.activityTab === 1

    implicitHeight: 30
    opacity: enabled ? 1 : 0.45
    leftPadding: 10
    rightPadding: 10
    Accessible.name: "OpenCode mode " + session.openCodeModeText + ", " + session.openCodeModeState + ". Click for usage details."

    background: StyledRect {
        variant: root.selected || root.down ? "focus" : root.hovered || root.visualFocus ? "common" : "internalbg"
        radius: Styling.radius(8)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.primary, root.visualFocus ? 0.9 : root.running || root.selected ? 0.55 : root.hovered ? 0.35 : 0.18)
    }

    contentItem: RowLayout {
        spacing: 8
        Rectangle {
            Layout.alignment: Qt.AlignVCenter
            implicitWidth: 7
            implicitHeight: 7
            radius: 3.5
            color: root.running ? Colors.primary : Colors.outline
            opacity: root.running ? 1 : 0.6
            SequentialAnimation on opacity {
                running: root.running && Config.animDuration > 0
                loops: Animation.Infinite
                NumberAnimation { to: 0.35; duration: Math.max(1, Motion.base * 3); easing.type: Motion.feedbackCurve }
                NumberAnimation { to: 1; duration: Math.max(1, Motion.base * 3); easing.type: Motion.feedbackCurve }
            }
        }
        StyledText {
            text: "OPENCODE"
            color: Colors.outline
            font.pixelSize: Styling.fontSize(-3)
            font.weight: Font.Medium
            font.letterSpacing: 1.2
        }
        StyledText {
            text: root.session.openCodeModeText.split(" · ")[0]
            color: Colors.overSurface
            font.pixelSize: Styling.fontSize(-2)
            font.weight: Font.DemiBold
        }
        StyledText {
            Layout.fillWidth: true
            text: root.session.openCodeModeState + (root.session.openCodeModeText.indexOf(" · ") >= 0
                ? " · " + root.session.openCodeModeText.substring(root.session.openCodeModeText.indexOf(" · ") + 3) : "")
            color: Colors.outline
            font.pixelSize: Styling.fontSize(-3)
            elide: Text.ElideRight
        }
    }

    onClicked: {
        // Plain OpenCode has no planner tab, so the chip toggles the activity view.
        if (session.isPlannerOpenCode) session.activityTab = 1;
        else {
            session.activityTab = session.activityTab === 1 ? 0 : 1;
            session.refreshPlanUsage(true);
        }
    }

    StyledToolTip {
        show: root.hovered
        tooltipText: "OpenCode mode: " + root.session.openCodeModeText
        description: (root.session.openCodeRoutesText || "Mode models load with the usage check.")
            + "\n" + (root.session.isPlannerOpenCode ? root.session.plannerName : "The session model")
            + " picks the mode for each task. Click for detailed usage."
    }
}
