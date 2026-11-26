pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config
import qs.modules.theme

Singleton {
    id: root
    readonly property bool ready: Config.initialLoadComplete
    readonly property bool enabled: Config.performance.liquidGlass
    readonly property string mode: Config.performance.liquidGlassMode
    readonly property real liquidity: Config.performance.liquidGlassLiquidity
    readonly property real refraction: Config.performance.liquidGlassRefraction
    readonly property real edgeLighting: Config.performance.liquidGlassEdgeLighting
    readonly property real fringing: Config.performance.liquidGlassFringing
    readonly property bool busy: applyProcess.running || debounce.running
    // Lniri is optional: the settings stay saved when it is not installed.
    readonly property bool compositorMissing: checked && detected === false
    property bool detected: true
    property bool checked: false
    property bool applied: false
    readonly property bool orbitRequested: !!Styling.orbit
    property bool orbitActive: false
    onOrbitRequestedChanged: schedule()
    property string error: ""

    function schedule() {
        if (ready) debounce.restart();
    }
    onReadyChanged: schedule()
    onEnabledChanged: schedule()
    onModeChanged: schedule()
    onLiquidityChanged: schedule()
    onRefractionChanged: schedule()
    onEdgeLightingChanged: schedule()
    onFringingChanged: schedule()
    Component.onCompleted: schedule()

    Timer {
        id: debounce
        interval: 120
        onTriggered: {
            if (applyProcess.running) {
                restart();
                return;
            }
            root.error = "";
            applyProcess.command = ["python3", Quickshell.shellDir + "/scripts/desktop_liquid_glass.py",
                root.enabled ? "true" : "false",
                Quickshell.env("HOME") + "/.cache/rebos_shell/niri-liquid-glass.kdl",
                root.mode, String(root.liquidity), String(root.refraction),
                String(root.edgeLighting), String(root.fringing), String(root.orbitRequested)];
            applyProcess.running = true;
        }
    }
    Process {
        id: applyProcess
        stdout: StdioCollector { id: output }
        stderr: StdioCollector { id: errors }
        onExited: exitCode => {
            try {
                const result = JSON.parse(output.text);
                if (exitCode === 0 && result.ok) {
                    root.checked = true;
                    root.applied = result.enabled;
                    root.orbitActive = result.orbitActive;
                    root.detected = result.compositor !== "missing";
                } else {
                    root.error = result.error || "Could not apply liquid glass settings.";
                }
            } catch (_) {
                root.error = errors.text.trim() || "Could not apply liquid glass settings.";
            }
            if (root.enabled !== root.applied && !root.error) root.schedule();
        }
    }
}
