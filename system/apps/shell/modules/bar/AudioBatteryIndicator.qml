pragma ComponentBehavior: Bound

import QtQuick
import Quickshell.Services.Pipewire
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.theme

Item {
    id: root
    objectName: "bar-controls"

    signal activated()

    implicitWidth: Styling.spacing(38)
    implicitHeight: Styling.spacing(30)

    readonly property string controlsStyle: Config.bar?.controlsStyle ?? "arcs"
    readonly property bool statusColors: Config.bar?.controlsStatusColors ?? true
    readonly property color batteryColor: statusColors && Battery.available
        ? BarAppearance.batteryStatusColor(Battery.percentage, Battery.isCharging)
        : BarAppearance.foregroundColor
    readonly property var output: Audio.sink?.audio ?? null
    readonly property real speakerLevel: Math.max(0, Math.min(1, output?.volume ?? 0))
    // Plain foreground when audible; a muted or missing sink dims.
    readonly property color speakerColor: statusColors && (output === null || output.muted)
        ? Qt.alpha(BarAppearance.foregroundColor, 0.4)
        : BarAppearance.foregroundColor
    readonly property bool micMuted: Audio.source?.audio?.muted ?? false
    readonly property bool micInUse: micLinks.linkGroups.some(link =>
        link.source === Audio.source && link.target?.isStream
        && link.target.name !== "quickshell-peak-monitor"
        && link.state === PwLinkState.Active)
    readonly property real micLevel: micMuted ? 1
        : peakMonitor.enabled && peakMonitor.peak > 0.05 ? Math.min(1, peakMonitor.peak) : 0
    readonly property color micColor: micMuted ? BarAppearance.activeColor
        : !statusColors || micInUse ? BarAppearance.foregroundColor
        : Qt.alpha(BarAppearance.foregroundColor, 0.4)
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
        visible: root.controlsStyle === "arcs"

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
        visible: root.controlsStyle === "arcs" && Battery.available
        // Sized to sit inside the flanking audio arc lines with even clearance
        // (the arcs span ~20px vertically and ~28px horizontally).
        width: Styling.spacing(9)
        height: Styling.spacing(13)

        Rectangle {
            id: batteryBody
            width: parent.width
            height: parent.height - Styling.spacing(2)
            radius: Styling.spacing(2)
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

    Item {
        id: rings
        anchors.fill: parent
        visible: root.controlsStyle === "rings"
        Accessible.ignored: true

        readonly property color trackColor: Qt.alpha(BarAppearance.foregroundColor, 0.18)

        Item {
            id: ringDial
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: parent.height
            height: parent.height

            Canvas {
                id: ringCanvas
                anchors.fill: parent
                antialiasing: true

                // Animated dial values; sweeps ease toward the real levels.
                property real displaySpeaker: root.speakerLevel
                property real displayBattery: Math.max(0, Math.min(1, Battery.percentage / 100))
                Behavior on displaySpeaker {
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                }
                Behavior on displayBattery {
                    NumberAnimation { duration: 200; easing.type: Easing.OutCubic }
                }

                onDisplaySpeakerChanged: requestPaint()
                onDisplayBatteryChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const center = width / 2;
                    const start = -Math.PI / 2;
                    const fullSweep = Math.PI * 2;
                    const batteryWidth = Math.max(1, Styling.spacing(2));
                    const speakerWidth = Math.max(1, Styling.spacing(1.5));
                    // Even gaps: one spacing unit from the dial edge to the
                    // battery ring and between the two ring edges.
                    const batteryRadius = center - Styling.spacing(1) - batteryWidth / 2;
                    const speakerRadius = batteryRadius - Styling.spacing(1)
                        - batteryWidth / 2 - speakerWidth / 2;

                    function stroke(radius, lineWidth, sweep, color) {
                        ctx.beginPath();
                        ctx.strokeStyle = color;
                        ctx.lineWidth = lineWidth;
                        ctx.lineCap = "round";
                        ctx.arc(center, center, radius, start, start + sweep, false);
                        ctx.stroke();
                    }

                    stroke(speakerRadius, speakerWidth, fullSweep, rings.trackColor);
                    if (ringCanvas.displaySpeaker > 0)
                        stroke(speakerRadius, speakerWidth, fullSweep * ringCanvas.displaySpeaker,
                            root.speakerColor);

                    if (Battery.available) {
                        stroke(batteryRadius, batteryWidth, fullSweep, rings.trackColor);
                        if (ringCanvas.displayBattery > 0)
                            stroke(batteryRadius, batteryWidth,
                                fullSweep * ringCanvas.displayBattery, root.batteryColor);
                    }
                }

                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                Connections {
                    target: root
                    function onSpeakerColorChanged() { ringCanvas.requestPaint(); }
                    function onBatteryColorChanged() { ringCanvas.requestPaint(); }
                }
                Connections {
                    target: rings
                    function onTrackColorChanged() { ringCanvas.requestPaint(); }
                }
                Connections {
                    target: Battery
                    function onAvailableChanged() { ringCanvas.requestPaint(); }
                }
            }

            Text {
                anchors.centerIn: parent
                visible: Battery.available
                text: Battery.isCharging ? Icons.lightning : Icons.batteryFull
                font.family: Icons.font
                font.pixelSize: Styling.fontSize(-5)
                color: root.batteryColor
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferFullHinting
            }
        }

        Canvas {
            id: micRing
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Styling.spacing(8)
            height: width
            antialiasing: true

            // With status colours off the muted dot stays plain foreground.
            readonly property color mutedColor: root.statusColors
                ? BarAppearance.activeColor
                : BarAppearance.foregroundColor
            readonly property real lineWidth: Math.max(1, Styling.spacing(1.25))

            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const center = width / 2;
                const start = -Math.PI / 2;
                const fullSweep = Math.PI * 2;

                if (root.micMuted) {
                    // Muted: a filled dot.
                    ctx.fillStyle = micRing.mutedColor;
                    ctx.beginPath();
                    ctx.arc(center, center, width * 0.18, 0, fullSweep, false);
                    ctx.fill();
                    return;
                }

                if (!root.micInUse) {
                    // Idle dimming is already baked into micColor.
                    ctx.fillStyle = root.micColor;
                    ctx.beginPath();
                    ctx.arc(center, center, width * 0.12, 0, fullSweep, false);
                    ctx.fill();
                    return;
                }

                // Live: a ring that grows with micLevel.
                const radius = center - lineWidth;
                ctx.lineCap = "round";
                ctx.lineWidth = lineWidth;
                ctx.strokeStyle = rings.trackColor;
                ctx.beginPath();
                ctx.arc(center, center, radius, start, start + fullSweep, false);
                ctx.stroke();

                if (root.micLevel > 0) {
                    ctx.strokeStyle = root.micColor;
                    ctx.beginPath();
                    ctx.arc(center, center, radius, start, start + fullSweep * root.micLevel, false);
                    ctx.stroke();
                }
            }

            onMutedColorChanged: requestPaint()
            onLineWidthChanged: requestPaint()
            onWidthChanged: requestPaint()
            onHeightChanged: requestPaint()

            Connections {
                target: root
                function onMicMutedChanged() { micRing.requestPaint(); }
                function onMicInUseChanged() { micRing.requestPaint(); }
                function onMicLevelChanged() { micRing.requestPaint(); }
                function onMicColorChanged() { micRing.requestPaint(); }
            }
        }

        onVisibleChanged: {
            if (visible) {
                ringCanvas.requestPaint();
                micRing.requestPaint();
            }
        }
    }

    Item {
        id: bars
        anchors.fill: parent
        visible: root.controlsStyle === "bars"
        Accessible.ignored: true

        readonly property color trackColor: Qt.alpha(BarAppearance.foregroundColor, 0.18)
        readonly property real pillHeight: Styling.spacing(3)

        Rectangle {
            // Speaker level, top pill.
            y: Styling.spacing(3)
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width * 0.72
            height: bars.pillHeight
            radius: height / 2
            color: bars.trackColor

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(parent.width, parent.width * root.speakerLevel)
                height: parent.height
                radius: height / 2
                color: root.speakerColor
            }
        }

        Rectangle {
            // Battery charge, middle and widest pill.
            anchors.centerIn: parent
            width: parent.width
            height: bars.pillHeight
            radius: height / 2
            color: bars.trackColor
            visible: Battery.available

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.max(0, parent.width
                    * Math.max(0, Math.min(1, Battery.percentage / 100)))
                height: parent.height
                radius: height / 2
                color: root.batteryColor
            }
        }

        Rectangle {
            // Mic level, bottom pill; full and accented when muted.
            y: parent.height - Styling.spacing(3) - height
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width * 0.72
            height: bars.pillHeight
            radius: height / 2
            color: bars.trackColor

            Rectangle {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(parent.width, parent.width * root.micLevel)
                height: parent.height
                radius: height / 2
                color: root.micColor
            }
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
