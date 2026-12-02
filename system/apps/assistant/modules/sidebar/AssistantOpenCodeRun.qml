import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.theme

// One `opencode run` started by the planner: what it was asked, which
// mode/model is doing it, whether it is still going, and its live output.
StyledRect {
    id: card

    required property var modelData
    property var session: Ai.activeSession
    property bool showCommand: false
    property bool showAll: false

    readonly property bool failed: modelData.status === "failed"
    readonly property bool done: modelData.status === "completed"
    readonly property bool live: !failed && !done
    readonly property string modeName: modelData.mode.charAt(0).toUpperCase() + modelData.mode.slice(1)
    readonly property var modeInfo: session.openCodeModes[modelData.mode]
    readonly property var lines: modelData.output.split("\n").filter(l => l.trim() !== "")
    readonly property string lastLine: lines.length ? lines[lines.length - 1].trim() : ""
    readonly property string stateText: failed ? "Failed" : done ? "Done"
        : (session.openCodeActiveToolId === modelData.id ? session.openCodeModeState : "Starting")
    readonly property color stateColor: failed ? Colors.error : done ? Colors.outline : Colors.primary
    readonly property string logText: {
        const all = showAll ? lines : lines.slice(-12);
        const text = all.join("\n");
        return text.length > 6000 ? "…" + text.slice(-6000) : text;
    }

    variant: "internalbg"
    radius: Styling.radius(8)
    height: body.height + 20
    border.width: Config.controlBorderWidth
    border.color: Qt.alpha(card.stateColor, live ? 0.55 : 0.2)

    Column {
        id: body
        x: 10
        y: 10
        width: parent.width - 20
        spacing: 6

        RowLayout {
            width: parent.width
            spacing: 8
            Rectangle {
                Layout.alignment: Qt.AlignVCenter
                implicitWidth: 8
                implicitHeight: 8
                radius: 4
                color: card.stateColor
                SequentialAnimation on opacity {
                    running: card.live
                    loops: Animation.Infinite
                    NumberAnimation { to: 0.3; duration: 700 }
                    NumberAnimation { to: 1; duration: 700 }
                }
            }
            StyledText {
                text: card.modeName
                color: Colors.overSurface
                font.pixelSize: Styling.fontSize(-1)
                font.weight: Font.DemiBold
            }
            StyledText {
                Layout.fillWidth: true
                text: card.modeInfo && card.modeInfo.name ? "· " + card.modeInfo.name : ""
                color: Colors.outline
                elide: Text.ElideRight
                font.pixelSize: Styling.fontSize(-2)
            }
            StyledText {
                text: card.stateText
                color: card.stateColor
                font.pixelSize: Styling.fontSize(-2)
                font.weight: Font.DemiBold
            }
        }

        StyledText {
            width: parent.width
            visible: card.modelData.task !== ""
            text: card.modelData.task
            color: Colors.overSurface
            wrapMode: Text.Wrap
            maximumLineCount: 3
            elide: Text.ElideRight
            font.pixelSize: Styling.fontSize(-1)
        }

        // Latest thing the run printed, so progress reads at a glance.
        StyledText {
            width: parent.width
            visible: card.live && card.lastLine !== ""
            text: "▸ " + card.lastLine
            color: Colors.primary
            elide: Text.ElideRight
            font.family: "monospace"
            font.pixelSize: Styling.fontSize(-2)
        }
        StyledText {
            width: parent.width
            visible: card.live && card.lastLine === ""
            text: "Waiting for output…"
            color: Colors.outline
            font.pixelSize: Styling.fontSize(-2)
        }

        Rectangle {
            width: parent.width
            height: logBox.height + 12
            visible: card.lines.length > 0
            radius: Styling.radius(6)
            color: Qt.alpha(Colors.shadow, 0.25)
            StyledText {
                id: logBox
                x: 6
                y: 6
                width: parent.width - 12
                text: card.logText
                color: Colors.overSurface
                opacity: 0.85
                wrapMode: Text.WrapAnywhere
                font.family: "monospace"
                font.pixelSize: Styling.fontSize(-2)
            }
        }

        RowLayout {
            width: parent.width
            spacing: 12
            StyledText {
                text: card.lines.length + (card.lines.length === 1 ? " line" : " lines")
                color: Colors.outline
                font.pixelSize: Styling.fontSize(-3)
            }
            Item { Layout.fillWidth: true }
            StyledText {
                visible: card.lines.length > 12
                text: card.showAll ? "Show latest" : "Show all"
                color: Colors.primary
                font.pixelSize: Styling.fontSize(-3)
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: card.showAll = !card.showAll }
            }
            StyledText {
                text: card.showCommand ? "Hide command" : "Show command"
                color: Colors.primary
                font.pixelSize: Styling.fontSize(-3)
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: card.showCommand = !card.showCommand }
            }
        }

        StyledText {
            width: parent.width
            visible: card.showCommand
            text: card.modelData.command
            color: Colors.outline
            wrapMode: Text.WrapAnywhere
            font.family: "monospace"
            font.pixelSize: Styling.fontSize(-3)
        }
    }
}
