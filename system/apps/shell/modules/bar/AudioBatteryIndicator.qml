pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Pipewire
import qs.modules.components
import qs.modules.services
import qs.modules.theme

Item {
    id: root
    objectName: "bar-controls"

    signal activated()

    implicitWidth: Styling.spacing(38)
    implicitHeight: Styling.spacing(30)

    readonly property var output: Audio.sink?.audio ?? null
    readonly property real speakerLevel: Math.max(0, Math.min(1, output?.volume ?? 0))
    readonly property color speakerColor: BarAppearance.controlColor(output !== null && !output.muted)
    readonly property bool micMuted: Audio.source?.audio?.muted ?? false
    readonly property bool micInUse: micLinks.linkGroups.some(link =>
        link.source === Audio.source && link.target?.isStream
        && link.target.name !== "quickshell-peak-monitor"
        && link.state === PwLinkState.Active)
    readonly property real micLevel: micMuted ? 1
        : peakMonitor.enabled && peakMonitor.peak > 0.05 ? Math.min(1, peakMonitor.peak) : 0
    readonly property color micColor: micMuted ? BarAppearance.activeColor : BarAppearance.foregroundColor
    Accessible.role: Accessible.Button
    Accessible.name: "Audio controls"
    Accessible.onPressAction: root.activated()

    PwNodeLinkTracker {
        id: micLinks
        node: root.visible ? Audio.source : null
    }

    PwObjectTracker {
        objects: micLinks.linkGroups
    }

    PwNodePeakMonitor {
        id: peakMonitor
        node: Audio.source
        // Gate capture on a real consumer, excluding our own monitoring stream.
        enabled: root.visible && root.micInUse && !root.micMuted
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.alpha(BarAppearance.activeColor, 0.12)
        visible: pointer.containsMouse
    }

    Canvas {
        id: arcs
        anchors.fill: parent
        antialiasing: true

        readonly property color trackColor: Qt.alpha(BarAppearance.foregroundColor, 0.18)

        onPaint: {
            const ctx = getContext("2d");
            ctx.reset();
            const radius = Math.min(width * 0.39, height * 0.54);
            const bottom = Math.PI * 0.23;
            const sweep = bottom * 2;
            ctx.lineWidth = Styling.spacing(2);
            ctx.lineCap = "round";

            function stroke(start, end, color) {
                ctx.beginPath();
                ctx.strokeStyle = color;
                ctx.arc(width / 2, height / 2, radius, start, end, end < start);
                ctx.stroke();
            }

            stroke(Math.PI - bottom, Math.PI + bottom, trackColor);
            if (root.speakerLevel > 0)
                stroke(Math.PI - bottom, Math.PI - bottom + sweep * root.speakerLevel, root.speakerColor);
            if (root.micLevel > 0)
                stroke(bottom, bottom - sweep * root.micLevel, root.micColor);
        }

        onTrackColorChanged: requestPaint()
        Connections {
            target: root
            function onSpeakerLevelChanged() { arcs.requestPaint(); }
            function onSpeakerColorChanged() { arcs.requestPaint(); }
            function onMicLevelChanged() { arcs.requestPaint(); }
            function onMicColorChanged() { arcs.requestPaint(); }
        }
    }

    Item {
        objectName: "bar-battery"
        anchors.centerIn: parent
        visible: Battery.available
        width: Styling.spacing(10)
        height: Styling.spacing(17)

        Rectangle {
            id: batteryBody
            width: parent.width
            height: parent.height - Styling.spacing(2)
            radius: Styling.spacing(3)
            border.width: Math.max(1, Styling.spacing(1.5))
            border.color: BarAppearance.foregroundColor
            color: "transparent"

            Rectangle {
                readonly property real inset: batteryBody.border.width + Styling.spacing(1)
                x: inset
                y: batteryBody.height - inset - height
                width: Math.max(0, batteryBody.width - inset * 2)
                height: Math.max(0, batteryBody.height - inset * 2)
                    * Math.max(0, Math.min(1, Battery.percentage / 100))
                radius: Math.min(width, height) / 2
                color: batteryBody.border.color
            }
        }

        Rectangle {
            anchors.horizontalCenter: batteryBody.horizontalCenter
            anchors.bottom: batteryBody.top
            width: Styling.spacing(4)
            height: parent.height - batteryBody.height
            radius: height / 2
            color: batteryBody.border.color
        }
    }

    ScrollStepHandler {
        onStepped: steps => {
            if (root.output)
                root.output.volume = Math.max(0.05, Math.min(1, root.speakerLevel + steps * 0.02));
        }
    }

    MouseArea {
        id: pointer
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: Qt.PointingHandCursor
        onClicked: event => {
            if (event.button === Qt.RightButton)
                Audio.toggleMute();
            else
                root.activated();
        }
    }

    StyledToolTip {
        show: pointer.containsMouse
        tooltipText: root.Accessible.name
        description: "Scroll for volume · Right-click to mute speakers"
    }
}
