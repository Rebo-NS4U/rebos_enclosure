import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.config
import qs.modules.components
import qs.modules.theme

// Live log of one `opencode run`: the tail of its output in a monospace,
// scrollable area. Follows the newest line until the user scrolls away.
StyledRect {
    id: root
    objectName: "assistantOpenCodeLog"

    // Runs as built by AiSession.openCodeRuns: {id, mode, status, output, ...}.
    property var runs: []
    property string selectedId: ""
    property int maxLines: 200
    property bool follow: true
    property bool copied: false
    property bool expanded: true

    // Pinned run if it still exists, else the newest live run, else the newest.
    readonly property var run: {
        const list = runs || [];
        let pinned = null;
        let live = null;
        for (let i = 0; i < list.length; i++) {
            if (list[i].id === selectedId) pinned = list[i];
            if (list[i].status !== "failed" && list[i].status !== "completed") live = list[i];
        }
        return pinned || live || (list.length ? list[list.length - 1] : null);
    }
    readonly property bool live: !!run && run.status !== "failed" && run.status !== "completed"
    readonly property string logText: tail(run ? run.output : "")
    readonly property string lastLine: {
        const i = logText.lastIndexOf("\n");
        return logText.slice(i + 1).trim();
    }
    readonly property string stateText: !run ? "Idle" : live ? "Working" : run.status === "failed" ? "Failed" : "Finished"
    readonly property alias view: view

    function tail(output) {
        // Bound the work per chunk: only the end of a long output can be shown.
        let raw = String(output || "");
        if (raw.length > 100000) raw = raw.slice(raw.indexOf("\n", raw.length - 100000) + 1);
        raw = raw.replace(/\x1b\[[0-?]*[ -\/]*[@-~]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)|\x1b[@-Z\\-_]/g, "")
            .replace(/\r\n/g, "\n");
        let lines = raw.split("\n");
        while (lines.length && lines[lines.length - 1].trim() === "") lines.pop();
        return lines.slice(-maxLines).map(l => l.slice(l.lastIndexOf("\r") + 1)).join("\n");
    }
    function scrollToEnd() {
        scrolling = true;
        view.contentY = Math.max(0, view.contentHeight - view.height);
        scrolling = false;
    }
    function jumpToLatest() {
        follow = true;
        scrollToEnd();
    }
    function copyLog() {
        copyProcess.running = true;
        copyProcess.write(logText);
        copied = true;
        copiedTimer.restart();
    }
    property bool scrolling: false

    variant: "internalbg"
    radius: Styling.radius(8)
    implicitHeight: content.implicitHeight + 16
    height: implicitHeight
    border.width: Config.controlBorderWidth
    border.color: Qt.alpha(Colors.primary, live ? 0.45 : 0.2)

    Process {
        id: copyProcess
        stdinEnabled: true
        command: ["wl-copy"]
    }
    Timer {
        id: copiedTimer
        interval: 1500
        onTriggered: root.copied = false
    }

    ColumnLayout {
        id: content
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: 8
        spacing: 6

        // Same header as the chat's Activity card: title, state, fold toggle.
        Button {
            id: toggle
            objectName: "assistantOpenCodeToggle"
            Layout.fillWidth: true
            padding: 4
            background: Item {}
            Accessible.name: "Toggle OpenCode log"
            onClicked: root.expanded = !root.expanded
            contentItem: RowLayout {
                StyledText {
                    text: "OpenCode" + (root.run ? " · " + root.run.mode : "")
                    color: Colors.overSurface
                    font.pixelSize: Styling.fontSize(-1)
                    font.weight: Font.DemiBold
                }
                StyledText {
                    Layout.fillWidth: true
                    text: root.stateText
                    color: root.live ? Colors.primary : Colors.outline
                    font.pixelSize: Styling.fontSize(-2)
                    horizontalAlignment: Text.AlignRight
                }
                StyledText { text: root.expanded ? "▴" : "▾"; color: Colors.primary }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            visible: !!root.run && root.run.task !== ""
            text: root.run ? root.run.task : ""
            color: Colors.overSurface
            wrapMode: Text.WordWrap
            maximumLineCount: 3
            elide: Text.ElideRight
            font.pixelSize: Styling.fontSize(0)
            font.weight: Font.DemiBold
        }

        // The latest line, always visible even when the log is folded.
        StyledText {
            Layout.fillWidth: true
            Layout.leftMargin: 4
            Layout.rightMargin: 4
            visible: root.lastLine !== ""
            text: root.lastLine
            color: Colors.overSurface
            elide: Text.ElideRight
            font.pixelSize: Styling.fontSize(-1)
        }

        RowLayout {
            Layout.fillWidth: true
            visible: root.expanded
            spacing: 8
            StyledText {
                Layout.fillWidth: true
                text: root.run ? (root.live ? (root.follow ? "Following latest" : "Paused") : "Read-only") : ""
                color: Colors.outline
                font.pixelSize: Styling.fontSize(-2)
            }
            Button {
                id: jumpButton
                objectName: "assistantOpenCodeJump"
                visible: !root.follow && root.logText !== ""
                padding: 6
                background: StyledRect {
                    variant: jumpButton.hovered ? "common" : "transparent"
                    radius: Styling.radius(4)
                }
                contentItem: StyledText {
                    text: "Jump to latest"
                    color: Colors.primary
                    font.pixelSize: Styling.fontSize(-2)
                }
                onClicked: root.jumpToLatest()
            }
            Button {
                id: copyButton
                objectName: "assistantOpenCodeCopy"
                enabled: root.logText !== ""
                padding: 6
                background: StyledRect {
                    variant: copyButton.hovered ? "common" : "transparent"
                    radius: Styling.radius(4)
                }
                contentItem: StyledText {
                    text: root.copied ? "Copied" : "Copy"
                    color: copyButton.enabled ? Colors.primary : Colors.outline
                    font.pixelSize: Styling.fontSize(-2)
                }
                onClicked: root.copyLog()
            }
        }

        // Run selector, only when there is more than one run to choose from.
        Flow {
            Layout.fillWidth: true
            visible: root.expanded && root.runs.length > 1
            spacing: 4
            Repeater {
                model: root.runs.length > 1 ? [{id: "", label: "Newest live"}].concat(root.runs.map((r, i) => ({
                    id: r.id, label: "#" + (i + 1) + " " + r.mode + (r.status === "failed" ? " ✕" : r.status === "completed" ? " ✓" : " ●")}))) : []
                delegate: Button {
                    id: choice
                    required property var modelData
                    readonly property bool selected: modelData.id === "" ? root.selectedId === ""
                        : (root.selectedId !== "" && root.run && root.run.id === modelData.id)
                    padding: 8
                    Accessible.name: modelData.label + (selected ? ", selected" : "")
                    background: StyledRect {
                        variant: choice.selected ? "focus" : choice.hovered ? "common" : "transparent"
                        radius: Styling.radius(4)
                        border.width: choice.selected ? Config.controlBorderWidth : 0
                        border.color: Qt.alpha(Colors.primary, 0.4)
                    }
                    contentItem: StyledText {
                        text: (choice.selected ? "✓ " : "") + choice.modelData.label
                        color: choice.selected ? Colors.primary : Colors.overSurface
                        font.pixelSize: Styling.fontSize(-2)
                    }
                    onClicked: {
                        root.selectedId = modelData.id;
                        root.jumpToLatest();
                    }
                }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.preferredHeight: 220
            visible: root.expanded
            radius: Styling.radius(6)
            color: Qt.alpha(Colors.shadow, 0.25)

            Flickable {
                id: view
                anchors.fill: parent
                anchors.margins: 6
                clip: true
                contentWidth: width
                contentHeight: logEdit.height
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}

                // A scroll the user made (not ours) decides whether to follow.
                onContentYChanged: if (!root.scrolling)
                    root.follow = contentY + height >= contentHeight - 2
                onContentHeightChanged: if (root.follow) root.scrollToEnd()
                onHeightChanged: if (root.follow) root.scrollToEnd()

                TextEdit {
                    id: logEdit
                    width: view.width - 10
                    readOnly: true
                    selectByMouse: true
                    text: root.logText
                    color: Colors.overSurface
                    opacity: 0.9
                    wrapMode: TextEdit.WrapAnywhere
                    font.family: "monospace"
                    font.pixelSize: Styling.fontSize(-2)
                }
            }

            StyledText {
                anchors.centerIn: parent
                visible: root.logText === ""
                text: !root.run ? "No OpenCode run yet" : root.live ? "Waiting for output…" : "This run printed no output"
                color: Colors.outline
                font.pixelSize: Styling.fontSize(-2)
            }
        }
    }
}
