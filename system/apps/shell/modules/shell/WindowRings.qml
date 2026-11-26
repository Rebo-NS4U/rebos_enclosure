import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.config
import qs.modules.services
import qs.modules.theme

// Orbit-style linework around niri windows, replacing the compositor border
// (disabled in the generated niri-colors.kdl). The focused window carries a
// thin crisp accent ring, a faint inner echo ring and a few tiny pixel stars
// drifting along the edge; every other window keeps one dim, quiet ring.
//
// Geometry: niri 26.04 reports `tile_pos_in_workspace_view: null` for tiled
// windows and exposes no scroll offset, so the tile grid is simulated from
// `pos_in_scrolling_layout` + `tile_size` and the per-workspace scroll view is
// tracked here (assumptions, all calibrated against the live compositor):
//  - layout{} constants from config-quickshell.kdl: gaps 4, no struts,
//    center-focused-column "never". The bar's layer-shell exclusive zone is
//    the only reservation niri honors when tiling.
//  - Columns are laid out left to right: x = previous widths + gaps; stacked
//    rows in a column share x and stack from the workspace top with gaps.
//  - Scrolling: the view keeps the focused column fully inside the tiled
//    area (never centered; a column wider than the view aligns to its left
//    edge), is clamped so no empty space trails the last column, and rests
//    at 0 when every column fits.
//  - Floating windows report `tile_pos_in_workspace_view` in OUTPUT
//    coordinates (verified live: a floated off-screen tile clamps flush to
//    the monitor edge), so their rects are used directly.
//  - Window rects are tile rects inset by `window_offset_in_tile`, which is
//    zero now that the solid border is off.
Item {
    id: root

    required property ShellScreen screen

    // Wired exactly like ReservationWindows so the simulated work area
    // matches what niri actually reserves for the bar.
    property bool barEnabled: true
    property int barSize: 0
    property int barOuterMargin: 0
    property string barPosition: "top"

    readonly property int layoutGap: 4
    // The ring runs in the outer gap, centered just outside the window edge.
    readonly property real ringOffset: 1.5
    readonly property int ringPad: 2
    readonly property int starCount: 5

    // Star animation clock (seconds) plus activity bookkeeping for pausing.
    property real time: 0
    property real wallSeconds: Date.now() / 1000
    property real lastActivity: wallSeconds
    property bool hasFocusedRing: false
    // Per-workspace scroll offset (pixels) of niri's scrolling layout.
    property var scrollViews: ({})

    readonly property color orbitAccent: Styling.orbit?.accent ?? "transparent"
    readonly property color orbitPaper: Styling.orbit?.paper ?? "transparent"
    readonly property color ringAccent: root.orbitAccent.a > 0
        ? root.wellContrast(root.orbitPaper, root.orbitAccent) : Colors.primary

    // Mirrors OrbitColors.js wellColor(): lift or shade the accent against the
    // wallpaper paper until it clears a 3:1 contrast ratio, so the ring reads
    // on any wall, exactly like the Orbit wallpaper's own ring.
    function wellContrast(paper, accent) {
        function linear(value) {
            return value <= 0.04045 ? value / 12.92 : Math.pow((value + 0.055) / 1.055, 2.4);
        }
        function luminance(color) {
            return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b);
        }
        const background = luminance(paper);
        const edge = background < 0.179 ? 1 : 0;
        for (let step = 0; step <= 32; step++) {
            const amount = step / 32;
            const candidate = Qt.rgba(accent.r + (edge - accent.r) * amount,
                                      accent.g + (edge - accent.g) * amount,
                                      accent.b + (edge - accent.b) * amount, 1);
            const foreground = luminance(candidate);
            if ((Math.max(background, foreground) + 0.05)
                    / (Math.min(background, foreground) + 0.05) >= 3)
                return candidate;
        }
        return accent;
    }

    function recompute() {
        const monitor = NiriService.monitorFor(root.screen);
        if (!monitor || monitor.width <= 0 || monitor.height <= 0) {
            syncRings([]);
            return;
        }
        if (NiriService.overviewOpen
                || (NiriService.fullscreenOutputs || []).indexOf(monitor.name) >= 0) {
            syncRings([]);
            return;
        }
        const workspace = (NiriService.workspaces.values || []).find(
            value => value.output === monitor.name && value.active);
        if (!workspace) {
            syncRings([]);
            return;
        }

        const barExclusive = root.barEnabled
            && ((Config.bar?.style ?? "default") !== "island" || (Config.bar?.pinned ?? false))
            ? Math.max(0, root.barSize - root.barOuterMargin) : 0;
        const topInset = root.barPosition === "top" ? barExclusive : 0;
        const bottomInset = root.barPosition === "bottom" ? barExclusive : 0;
        // Tiled area: the work area inset by the outer gaps.
        const areaX = root.layoutGap;
        const areaY = topInset + root.layoutGap;
        const areaWidth = monitor.width - 2 * root.layoutGap;
        const areaHeight = monitor.height - topInset - bottomInset - 2 * root.layoutGap;

        const windows = (NiriService.clients.values || []).filter(
            client => client.workspace.id === workspace.id);
        // window_size / window_offset_in_tile only exist on the raw payloads.
        const layouts = {};
        (NiriService.rawWindows || []).forEach(window => {
            layouts[Number(window.id)] = window.layout || {};
        });

        // Tiled columns: x_i = previous widths + gaps, rows stack in-column.
        const columns = [];
        windows.forEach(client => {
            if (client.floating || client.fullscreen)
                return;
            const column = Number((client.scrollingPosition || [0, 0])[0] || 0);
            const row = Number((client.scrollingPosition || [0, 0])[1] || 1);
            if (column < 1)
                return;
            const width = Number((client.size || [0, 0])[0]);
            const height = Number((client.size || [0, 0])[1]);
            let entry = columns.find(item => item.column === column);
            if (!entry) {
                entry = { column: column, width: 0, rows: [] };
                columns.push(entry);
            }
            entry.width = Math.max(entry.width, width);
            entry.rows.push({ row: row, client: client, height: height });
        });
        columns.sort((left, right) => left.column - right.column);
        let totalWidth = 0;
        columns.forEach((entry, index) => {
            entry.x = index === 0 ? 0 : totalWidth + root.layoutGap;
            totalWidth = entry.x + entry.width;
            entry.rows.sort((left, right) => left.row - right.row);
            let rowY = 0;
            entry.rows.forEach((rowEntry, rowIndex) => {
                rowEntry.y = rowIndex === 0 ? 0 : rowY + root.layoutGap;
                rowY = rowEntry.y + rowEntry.height;
            });
        });

        // Minimal scroll so the focused column stays fully inside the view.
        let view = root.scrollViews[workspace.id] ?? 0;
        const maxView = Math.max(0, totalWidth - areaWidth);
        view = Math.min(view, maxView);
        const active = windows.find(client => client.id === workspace.activeWindowId)
            ?? windows.find(client => client.is_focused);
        const activeColumn = active && !active.floating && !active.fullscreen && columns.length > 0
            ? columns.find(entry => entry.column === Number(active.scrollingPosition[0])) : null;
        if (activeColumn) {
            const left = activeColumn.x;
            const right = activeColumn.x + activeColumn.width;
            if (left < view)
                view = left;
            else if (right - view > areaWidth)
                view = right - areaWidth;
        }
        view = Math.max(0, Math.min(view, maxView));
        root.scrollViews[workspace.id] = view;

        const ringRadius = Config.roundness + root.layoutGap / 2;
        const entries = [];
        columns.forEach(entry => {
            entry.rows.forEach(rowEntry => {
                const client = rowEntry.client;
                const layout = layouts[client.id] || {};
                const offsets = layout.window_offset_in_tile || [0, 0];
                const windowSize = layout.window_size || client.size || [0, 0];
                pushRing(entries, monitor, client,
                         areaX + entry.x - view + Number(offsets[0] || 0),
                         areaY + rowEntry.y + Number(offsets[1] || 0),
                         Number(windowSize[0] || 0), Number(windowSize[1] || 0),
                         ringRadius, false);
            });
        });
        windows.forEach(client => {
            if (!client.floating)
                return;
            // Floating rects are already in output coordinates.
            pushRing(entries, monitor, client,
                     Number((client.at || [0, 0])[0] || 0),
                     Number((client.at || [0, 0])[1] || 0),
                     Number((client.size || [0, 0])[0] || 0),
                     Number((client.size || [0, 0])[1] || 0),
                     ringRadius, true);
        });
        syncRings(entries);
    }

    // Ring rect = window rect grown by ringOffset (the stroke then centers in
    // the outer gap), clamped to the output; off-screen tiles are skipped.
    function pushRing(entries, monitor, client, x, y, width, height, radius, floating) {
        if (!client || client.fullscreen || width <= 0 || height <= 0)
            return;
        const left = Math.max(0, x - root.ringOffset);
        const top = Math.max(0, y - root.ringOffset);
        const right = Math.min(monitor.width, x + width + root.ringOffset);
        const bottom = Math.min(monitor.height, y + height + root.ringOffset);
        if (right - left < 2 || bottom - top < 2)
            return;
        entries.push({
            winId: client.id, x: left, y: top,
            width: right - left, height: bottom - top,
            radius: radius, focused: client.is_focused === true,
            floating: floating === true
        });
    }

    // Rows are keyed by window id so delegates survive updates and the spring
    // animations carry the rings between geometry changes.
    function syncRings(entries) {
        const ids = entries.map(entry => entry.winId);
        for (let index = ringModel.count - 1; index >= 0; index--) {
            if (ids.indexOf(ringModel.get(index).winId) < 0)
                ringModel.remove(index);
        }
        entries.forEach((entry, index) => {
            let row = -1;
            for (let scan = index; scan < ringModel.count; scan++) {
                if (ringModel.get(scan).winId === entry.winId) {
                    row = scan;
                    break;
                }
            }
            const roles = {
                winId: entry.winId, rx: entry.x, ry: entry.y,
                rw: entry.width, rh: entry.height,
                radius: entry.radius, focused: entry.focused,
                zIndex: entry.floating ? 1 : 0
            };
            if (row < 0) {
                ringModel.insert(index, roles);
            } else {
                if (row !== index)
                    ringModel.move(row, index, 1);
                Object.keys(roles).forEach(name => {
                    if (name !== "winId")
                        ringModel.setProperty(index, name, roles[name]);
                });
            }
        });
        root.hasFocusedRing = entries.some(entry => entry.focused);
    }

    // Point on a rounded-rect path, clockwise from the top edge, in rect-local
    // coordinates. Used to drift the star dots along the ring.
    function pathPoint(width, height, radius, fraction) {
        const insetWidth = Math.max(width - 2 * radius, 0);
        const insetHeight = Math.max(height - 2 * radius, 0);
        const arc = Math.PI * radius / 2;
        const lengths = [insetWidth, arc, insetHeight, arc, insetWidth, arc, insetHeight, arc];
        let total = 0;
        lengths.forEach(length => total += length);
        if (total <= 0)
            return Qt.point(radius, radius);
        let distance = fraction * total;
        for (let index = 0; index < lengths.length; index++) {
            if (distance > lengths[index]) {
                distance -= lengths[index];
                continue;
            }
            switch (index) {
            case 0:
                return Qt.point(radius + distance, 0);
            case 1: {
                const angle = -Math.PI / 2 + distance / radius;
                return Qt.point(insetWidth + radius + Math.cos(angle) * radius,
                               radius + Math.sin(angle) * radius);
            }
            case 2:
                return Qt.point(width, radius + distance);
            case 3: {
                const angle = distance / radius;
                return Qt.point(insetWidth + radius + Math.cos(angle) * radius,
                                insetHeight + radius + Math.sin(angle) * radius);
            }
            case 4:
                return Qt.point(insetWidth + radius - distance, height);
            case 5: {
                const angle = Math.PI / 2 + distance / radius;
                return Qt.point(radius + Math.cos(angle) * radius,
                                insetHeight + radius + Math.sin(angle) * radius);
            }
            case 6:
                return Qt.point(0, insetHeight + radius - distance);
            default: {
                const angle = Math.PI + distance / radius;
                return Qt.point(radius + Math.cos(angle) * radius,
                                radius + Math.sin(angle) * radius);
            }
            }
        }
        return Qt.point(radius, 0);
    }

    function starFraction(index) {
        // One slow loop per minute or three; steady brightness, slight twinkle.
        let fraction = root.time * (0.004 + index * 0.0015) + index / root.starCount;
        fraction -= Math.floor(fraction);
        return fraction;
    }

    Item {
        id: noInputRegion
        width: 0
        height: 0
        visible: false
    }

    ListModel {
        id: ringModel
    }

    // Stars tick only while the focused ring is visible, the output is not
    // fullscreen or in overview, and niri was active within the last minute.
    readonly property bool starAnimationActive: {
        if (SuspendManager.isSuspending || NiriService.overviewOpen)
            return false;
        if ((NiriService.fullscreenOutputs || []).indexOf(root.screen.name) >= 0)
            return false;
        if (!root.hasFocusedRing)
            return false;
        return root.wallSeconds - root.lastActivity < 60;
    }

    Timer {
        id: starClock
        interval: 100
        repeat: true
        running: root.starAnimationActive && !SuspendManager.isSuspending
        onTriggered: root.time += 0.1
    }

    // Wall clock only; niri data itself arrives through NiriService events.
    Timer {
        id: activityClock
        interval: 1000
        repeat: true
        running: !SuspendManager.isSuspending
        onTriggered: root.wallSeconds = Date.now() / 1000
    }

    PanelWindow {
        id: overlay
        screen: root.screen
        visible: true
        color: "transparent"
        anchors {
            left: true
            right: true
            top: true
            bottom: true
        }
        WlrLayershell.layer: WlrLayer.Top
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        WlrLayershell.namespace: "rebos_shell:windowrings"
        exclusionMode: ExclusionMode.Ignore
        mask: Region {
            item: noInputRegion
        }

        Repeater {
            model: ringModel
            delegate: ringDelegate
        }
    }

    Component {
        id: ringDelegate

        Item {
            id: ring

            required property int winId
            required property real rx
            required property real ry
            required property real rw
            required property real rh
            required property real radius
            required property bool focused
            required property int zIndex

            z: zIndex
            // The ShaderEffect samples with a little padding so the
            // anti-aliased stroke is never clipped by the item bounds.
            x: ring.rx - root.ringPad
            y: ring.ry - root.ringPad
            width: ring.rw + 2 * root.ringPad
            height: ring.rh + 2 * root.ringPad
            visible: ring.rw > 1 && ring.rh > 1

            // Approximate niri's springs: horizontal view movement is close to
            // critically damped (damping-ratio 1.0, stiffness 350, slowdown
            // 0.7) while resizes keep the default spring's slight overshoot.
            Behavior on x {
                SpringAnimation { spring: 3.5; damping: 0.45; epsilon: 0.25 }
            }
            Behavior on y {
                SpringAnimation { spring: 3.5; damping: 0.45; epsilon: 0.25 }
            }
            Behavior on width {
                SpringAnimation { spring: 3.5; damping: 0.3; epsilon: 0.25 }
            }
            Behavior on height {
                SpringAnimation { spring: 3.5; damping: 0.3; epsilon: 0.25 }
            }

            ShaderEffect {
                anchors.fill: parent
                fragmentShader: "WindowRing.frag.qsb"

                property color ringColor: Qt.rgba(root.ringAccent.r, root.ringAccent.g,
                    root.ringAccent.b, ring.focused ? 0.42 : 0.28)
                property size itemSize: Qt.size(parent.width, parent.height)
                property size ringSize: Qt.size(ring.rw, ring.rh)
                property real stroke: ring.focused ? 1.3 : 1.0
                property real cornerRadius: ring.radius
                property real innerAlpha: ring.focused ? 0.18 : 0.0
                property real innerInset: 4.0
                property real innerStroke: 1.0
            }

            // Tiny 2x2 pixel stars drifting along the focused ring, steady
            // brightness with the wallpaper's slow twinkle (Stars.frag).
            Repeater {
                model: ring.focused ? root.starCount : 0

                Rectangle {
                    width: 2
                    height: 2
                    radius: 0
                    antialiasing: false
                    color: root.ringAccent
                    x: root.pathPoint(parent.width - 2 * root.ringPad,
                        parent.height - 2 * root.ringPad, ring.radius,
                        root.starFraction(index)).x + root.ringPad - 1
                    y: root.pathPoint(parent.width - 2 * root.ringPad,
                        parent.height - 2 * root.ringPad, ring.radius,
                        root.starFraction(index)).y + root.ringPad - 1
                    opacity: 0.8 + 0.2 * Math.cos(root.time * (0.55 + index * 0.16)
                        + index * 1.26)
                }
            }
        }
    }

    Connections {
        target: NiriService
        function onRawEvent(event) {
            root.lastActivity = root.wallSeconds;
            // Outputs were rebuilt: forget the simulated scroll offsets.
            if (event.ConfigLoaded)
                root.scrollViews = ({});
            root.recompute();
        }
    }

    // Initial state arrives without an event; keep every rebuild covered.
    Connections {
        target: NiriService.clients
        function onValuesChanged() { root.recompute() }
    }
    Connections {
        target: NiriService.workspaces
        function onValuesChanged() { root.recompute() }
    }
    Connections {
        target: NiriService.monitors
        function onValuesChanged() { root.recompute() }
    }
    Connections {
        target: Config
        function onRoundnessChanged() { root.recompute() }
    }

    onBarEnabledChanged: recompute()
    onBarSizeChanged: recompute()
    onBarOuterMarginChanged: recompute()
    onBarPositionChanged: recompute()
    Component.onCompleted: recompute()
}
