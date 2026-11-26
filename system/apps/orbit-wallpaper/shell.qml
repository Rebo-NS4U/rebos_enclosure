pragma ComponentBehavior: Bound
import QtQuick
import "PlanetFamilies.js" as Families
import "OrbitColors.js" as OrbitColors
import "OrbitStars.js" as OrbitStars
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root
    readonly property string home: Quickshell.env("HOME")
    readonly property string orbitPath: home + "/.local/share/wallpapers/Orbit.png"

    OrbitPreferences { id: orbitPreferences }

    readonly property string fallbackStars: JSON.stringify(OrbitStars.create(orbitPreferences.starCount)
        .map(star => [star.homeX, star.homeY, star.size]))
    readonly property list<string> fallbackCommand: [
        "python3", Quickshell.shellPath("recolor-fallback.py"), orbitPath,
        String(orbitPreferences.paper), String(OrbitColors.wellColor(orbitPreferences.paper, orbitPreferences.accent)),
        String(orbitPreferences.ink), fallbackStars
    ]
    onFallbackCommandChanged: fallbackRefresh.restart()
    Component.onCompleted: fallbackRefresh.restart()

    Timer {
        id: fallbackRefresh
        interval: 150
        onTriggered: {
            if (fallbackWriter.running)
                return;
            fallbackWriter.command = root.fallbackCommand;
            fallbackWriter.running = true;
        }
    }

    Process {
        id: fallbackWriter
        onExited: code => {
            if (code !== 0)
                console.warn("Orbit PNG update failed:", fallbackError.text.trim());
            if (command.some((value, index) => value !== root.fallbackCommand[index]))
                fallbackRefresh.restart();
        }
        stderr: StdioCollector { id: fallbackError }
    }

    IpcHandler {
        target: "settings"
        function appearance(patch: string): string {
            const values = JSON.parse(patch);
            for (const key of ["paper", "ink", "accent"]) {
                if (typeof values[key] === "string" && /^#[0-9a-f]{6}$/i.test(values[key]))
                    orbitPreferences[key] = values[key];
            }
            if (Number.isFinite(values.orbitSpeed) && values.orbitSpeed >= 0 && values.orbitSpeed <= 3)
                orbitPreferences.orbitSpeed = values.orbitSpeed;
            if (Number.isInteger(values.starCount) && values.starCount >= 0 && values.starCount <= 2400)
                orbitPreferences.starCount = values.starCount;
            if (typeof values.showLabels === "boolean")
                orbitPreferences.showLabels = values.showLabels;
            if (typeof values.wellAction === "string" && (values.wellAction === ""
                || values.wellAction === "launcher"
                || (values.wellAction.startsWith("app:") && DesktopEntries.byId(values.wellAction.slice(4)))))
                orbitPreferences.wellAction = values.wellAction;
            if (values.renderMode === "dither" || values.renderMode === "cmyk")
                orbitPreferences.renderMode = values.renderMode;
            if (Number.isFinite(values.halftoneDotSize) && values.halftoneDotSize >= 4 && values.halftoneDotSize <= 32)
                orbitPreferences.halftoneDotSize = Math.round(values.halftoneDotSize * 2) / 2;
            if (values.halftoneSampling === "center" || values.halftoneSampling === "pixel")
                orbitPreferences.halftoneSampling = values.halftoneSampling;
            if (typeof values.halftoneOverlap === "boolean")
                orbitPreferences.halftoneOverlap = values.halftoneOverlap;
            if (Number.isFinite(values.halftoneGooeyness) && values.halftoneGooeyness >= 0 && values.halftoneGooeyness <= 1)
                orbitPreferences.halftoneGooeyness = Math.round(values.halftoneGooeyness * 100) / 100;
            if (values.halftoneInks === "press" || values.halftoneInks === "digital")
                orbitPreferences.halftoneInks = values.halftoneInks;
            if (["vivid", "light", "dark"].includes(values.halftoneStock))
                orbitPreferences.halftoneStock = values.halftoneStock;
            if (Number.isFinite(values.halftoneSmoothing) && values.halftoneSmoothing >= 0 && values.halftoneSmoothing <= 1)
                orbitPreferences.halftoneSmoothing = Math.round(values.halftoneSmoothing * 100) / 100;
            if (Number.isFinite(values.halftoneSoftness) && values.halftoneSoftness >= 0 && values.halftoneSoftness <= 1)
                orbitPreferences.halftoneSoftness = Math.round(values.halftoneSoftness * 100) / 100;
            if (Number.isFinite(values.halftoneGridNoise) && values.halftoneGridNoise >= 0 && values.halftoneGridNoise <= 1)
                orbitPreferences.halftoneGridNoise = Math.round(values.halftoneGridNoise * 100) / 100;
            if (Number.isFinite(values.halftoneContrast) && values.halftoneContrast >= 0 && values.halftoneContrast <= 2)
                orbitPreferences.halftoneContrast = Math.round(values.halftoneContrast * 100) / 100;
            if (Number.isFinite(values.halftoneGrain) && values.halftoneGrain >= 0 && values.halftoneGrain <= 1)
                orbitPreferences.halftoneGrain = Math.round(values.halftoneGrain * 100) / 100;
            if (Number.isFinite(values.halftoneGrainOverlay) && values.halftoneGrainOverlay >= 0 && values.halftoneGrainOverlay <= 1)
                orbitPreferences.halftoneGrainOverlay = Math.round(values.halftoneGrainOverlay * 100) / 100;
            return JSON.stringify(Object.assign(JSON.parse(root.appearance), {starfield: root.starfield}));
        }
    }

    property string starfield: ""
    readonly property string appearance: JSON.stringify({
                paper: String(orbitPreferences.paper), ink: String(orbitPreferences.ink),
                accent: String(orbitPreferences.accent), orbitSpeed: orbitPreferences.orbitSpeed,
                starCount: orbitPreferences.starCount, showLabels: orbitPreferences.showLabels,
                wellAction: orbitPreferences.wellAction,
                renderMode: orbitPreferences.renderMode,
                halftoneDotSize: orbitPreferences.halftoneDotSize,
                halftoneSampling: orbitPreferences.halftoneSampling,
                halftoneOverlap: orbitPreferences.halftoneOverlap,
                halftoneGooeyness: orbitPreferences.halftoneGooeyness,
                halftoneInks: orbitPreferences.halftoneInks,
                halftoneStock: orbitPreferences.halftoneStock,
                halftoneSmoothing: orbitPreferences.halftoneSmoothing,
                halftoneSoftness: orbitPreferences.halftoneSoftness,
                halftoneGridNoise: orbitPreferences.halftoneGridNoise,
                halftoneContrast: orbitPreferences.halftoneContrast,
                halftoneGrain: orbitPreferences.halftoneGrain,
                halftoneGrainOverlay: orbitPreferences.halftoneGrainOverlay
            })

    property var workspaces: []
    property var windows: []
    property var lastSeen: ({})
    property bool overviewOpen: false

    function outputCovered(name: string, width: real, height: real): bool {
        if (overviewOpen || width <= 0 || height <= 0)
            return false;
        const workspace = workspaces.find(space => space.output === name && space.is_active);
        const window = windows.find(item => item.id === workspace?.active_window_id);
        const size = window?.layout?.window_size;
        return !!size && !window.is_floating
            && Math.abs(size[0] - width) <= 1 && Math.abs(size[1] - height) <= 1;
    }

    function planetsForOutput(outputName: string): var {
        const byDesk = {};
        for (const window of windows) {
            if (window.workspace_id === null)
                continue;
            if (!byDesk[window.workspace_id])
                byDesk[window.workspace_id] = [];
            byDesk[window.workspace_id].push(window);
        }
        // Each occupied workspace owns one orbit.
        const visible = workspaces.filter(space => space.output === outputName
            && byDesk[space.id]);

        const result = [];
        visible.sort((a, b) => a.idx - b.idx).forEach((space, slot) => {
            for (const window of byDesk[space.id]) {
                result.push({
                    desk: space.id,
                    slot: slot,
                    windowId: window.id,
                    planetSeed: window.planetSeed,
                    titles: (window.title || "").trim() || window.app_id || "",
                    urgent: window.is_urgent ?? space.is_urgent
                });
            }
        });
        return result;
    }

    Process {
        command: ["niri", "msg", "--json", "event-stream"]
        running: true
        onExited: reconnect.restart()
        stdout: SplitParser {
            onRead: line => {
                const event = JSON.parse(line);
                if (event.WorkspacesChanged) {
                    root.workspaces = event.WorkspacesChanged.workspaces;
                }
                if (event.WorkspaceActivated) {
                    const activated = root.workspaces.find(space => space.id === event.WorkspaceActivated.id);
                    if (activated) {
                        root.workspaces = root.workspaces.map(space => space.output === activated.output
                            ? Object.assign({}, space, {is_active: space.id === activated.id}) : space);
                    }
                }
                if (event.WorkspaceActiveWindowChanged) {
                    const changed = event.WorkspaceActiveWindowChanged;
                    root.workspaces = root.workspaces.map(space => space.id === changed.workspace_id
                        ? Object.assign({}, space, {active_window_id: changed.active_window_id}) : space);
                }
                if (event.OverviewOpenedOrClosed)
                    root.overviewOpen = event.OverviewOpenedOrClosed.is_open;
                const focused = event.WorkspaceActivated?.focused ? event.WorkspaceActivated.id
                    : event.WorkspacesChanged?.workspaces.find(space => space.is_focused)?.id;
                if (focused !== undefined)
                    root.lastSeen = Object.assign({}, root.lastSeen, {[focused]: Date.now()});
                if (event.WindowsChanged)
                    root.windows = Families.assign(event.WindowsChanged.windows, root.windows);
                if (event.WindowOpenedOrChanged) {
                    const window = event.WindowOpenedOrChanged.window;
                    const updated = root.windows.filter(item => item.id !== window.id).concat([window]);
                    root.windows = Families.assign(updated, root.windows);
                }
                if (event.WindowClosed)
                    root.windows = root.windows.filter(window => window.id !== event.WindowClosed.id);
                if (event.WindowLayoutsChanged) {
                    const layouts = new Map(event.WindowLayoutsChanged.changes);
                    let resized = false;
                    const windows = root.windows.map(window => {
                        const size = layouts.get(window.id)?.window_size;
                        const previous = window.layout?.window_size;
                        if (!size || (size[0] === previous?.[0] && size[1] === previous?.[1]))
                            return window;
                        resized = true;
                        return Object.assign({}, window, {layout: layouts.get(window.id)});
                    });
                    if (resized)
                        root.windows = windows;
                }
                if (event.WorkspaceUrgencyChanged) {
                    const changed = event.WorkspaceUrgencyChanged;
                    root.workspaces = root.workspaces.map(space => space.id === changed.id
                        ? Object.assign({}, space, {is_urgent: changed.urgent}) : space);
                }
            }
        }
        id: eventStream
    }

    Timer {
        id: reconnect
        interval: 1000
        onTriggered: eventStream.running = true
    }

    FileView {
        id: wallpaperState
        path: root.home + "/.cache/rebos_shell/wallpapers.json"
        watchChanges: true
        onFileChanged: reload()
        JsonAdapter {
            id: state
            property string currentWall: ""
            property var perScreenWallpapers: ({})
            property string wallpaperMode: "crop"
        }
    }

    Variants {
        id: surfaces
        model: Quickshell.screens

        PanelWindow {
            id: panel
            required property var modelData
            screen: modelData
            readonly property string wallpaper: state.perScreenWallpapers[modelData.name] || state.currentWall
            readonly property real sceneWidth: state.wallpaperMode === "fit"
                ? Math.min(width, height * 16 / 9) : Math.max(width, height * 16 / 9)
            visible: wallpaper === root.orbitPath
            anchors { left: true; right: true; top: true; bottom: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Background
            WlrLayershell.namespace: "enclosure:orbit-wallpaper"
            WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
            color: orbitPreferences.paper

            // Render the panel texture outside the visible wallpaper with the same shaders.
            readonly property bool textureOutput: Quickshell.screens.find(output =>
                (state.perScreenWallpapers[output.name] || state.currentWall) === root.orbitPath)?.name === modelData.name
            readonly property string captureKey: visible && textureOutput ? root.appearance : ""
            onCaptureKeyChanged: {
                if (captureKey)
                    captureTimer.restart();
                else
                    captureTimer.stop();
            }
            Timer {
                id: captureTimer
                interval: 700
                onTriggered: {
                    const key = panel.captureKey;
                    if (!textureLoader.item)
                        return;
                    textureLoader.item.grabToImage(result => {
                        if (!panel.visible || key !== panel.captureKey)
                            return;
                        const prefix = root.home + "/.cache/rebos_shell/orbit-stars-" + panel.modelData.name;
                        // Keep the published image readable while writing the next frame.
                        const slot = root.starfield.startsWith("file://" + prefix + "-0.png?") ? 1 : 0;
                        const path = prefix + "-" + slot + ".png";
                        if (result.saveToFile(path))
                            root.starfield = "file://" + path + "?revision=" + Date.now();
                    }, Qt.size(1280, 720));
                }
            }
            Loader {
                id: textureLoader
                active: !!panel.captureKey
                x: -width
                width: 1280
                height: 720
                sourceComponent: sceneComponent
            }

            Loader {
                id: sceneLoader
                active: panel.visible
                anchors.centerIn: parent
                width: panel.sceneWidth
                height: width * 9 / 16
                sourceComponent: sceneComponent
            }

            // Fade in from the paper colour so the greeter's fade-out hands off smoothly.
            Rectangle {
                anchors.fill: parent
                color: orbitPreferences.paper
                visible: opacity > 0
                opacity: 1
                Component.onCompleted: opacity = 0
                Behavior on opacity { NumberAnimation { duration: 900; easing.type: Easing.InOutQuad } }
            }

            Component {
                id: sceneComponent
                Orbit {
                    id: scene
                    visible: panel.visible
                    starsOnly: parent === textureLoader
                    paused: starsOnly || root.outputCovered(panel.modelData.name, panel.width, panel.height)
                    planets: starsOnly ? [] : root.planetsForOutput(panel.modelData.name)
                    paper: orbitPreferences.paper
                    ink: orbitPreferences.ink
                    accent: orbitPreferences.accent
                    orbitSpeed: orbitPreferences.orbitSpeed
                    starCount: orbitPreferences.starCount
                    showLabels: orbitPreferences.showLabels && !starsOnly
                    renderMode: orbitPreferences.renderMode
                    halftoneDotSize: orbitPreferences.halftoneDotSize
                    halftoneSampling: orbitPreferences.halftoneSampling
                    halftoneOverlap: orbitPreferences.halftoneOverlap
                    halftoneGooeyness: orbitPreferences.halftoneGooeyness
                    halftoneInks: orbitPreferences.halftoneInks
                    halftoneStock: orbitPreferences.halftoneStock
                    halftoneSmoothing: orbitPreferences.halftoneSmoothing
                    halftoneSoftness: orbitPreferences.halftoneSoftness
                    halftoneGridNoise: orbitPreferences.halftoneGridNoise
                    halftoneContrast: orbitPreferences.halftoneContrast
                    halftoneGrain: orbitPreferences.halftoneGrain
                    halftoneGrainOverlay: orbitPreferences.halftoneGrainOverlay

                    onWorkspaceClicked: desk => Quickshell.execDetached(["python3",
                        Quickshell.shellPath("focus-workspace.py"), String(desk)])

                    onBackgroundClicked: Quickshell.execDetached(["python3",
                        Quickshell.shellPath("focus-workspace.py"), "--toggle-desktop", panel.modelData.name])

                    onWellClicked: {
                        const action = orbitPreferences.wellAction;
                        if (action === "launcher")
                            Quickshell.execDetached(["qs", "ipc", "-p", root.home + "/.config/quickshell",
                                "call", "rebos_shell", "run", "launcher"]);
                        else if (action.startsWith("app:"))
                            DesktopEntries.byId(action.slice(4))?.execute();
                    }
                }
            }

            IpcHandler {
                target: "orbit-" + panel.modelData.name
                function status(): string {
                    const scene = sceneLoader.item;
                    if (!scene) return JSON.stringify({visible: false, paused: true, planets: []});
                    return JSON.stringify({visible: scene.visible, paused: scene.paused,
                        frameInterval: scene.frameInterval,
                        time: scene.time, pulse: scene.pulse,
                        paper: String(scene.paper), ink: String(scene.ink), accent: String(scene.accent),
                        orbitSpeed: scene.orbitSpeed, starCount: scene.stars.length, showLabels: scene.showLabels,
                        turnovers: scene.turnoverCount,
                        cursorInside: scene.cursorInside, pointerIdle: scene.pointerIdle,
                        pointerDrift: scene.pointerDrift, pointerWake: scene.pointerWake.length,
                        pointerRipple: scene.idleRippleAge,
                        transitioning: scene.stars.filter(star => scene.starEffectActive(star)).length,
                        dying: scene.deaths.map(body => body.desk), hovered: scene.hovered, dragging: scene.dragging, planets: scene.placed});
                }
            }
        }
    }
}
