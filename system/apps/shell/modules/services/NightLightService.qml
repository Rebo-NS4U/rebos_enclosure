pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property int minTemperature: 2500
    readonly property int maxTemperature: 6500
    property int temperature: 4500
    property bool active: false
    property bool desiredActive: false
    property bool available: true
    property string lastError: ""
    property bool restored: false
    property bool shuttingDown: false
    property bool restarting: false
    property int pendingTemperature: -1
    property int requestedTemperature: maxTemperature
    readonly property real normalizedTemperature: (temperature - minTemperature) / (maxTemperature - minTemperature)

    function clampTemperature(value) {
        return Math.max(minTemperature, Math.min(maxTemperature, Math.round(value / 20) * 20));
    }

    function setTemperature(value) {
        root.temperature = clampTemperature(value);
        if (StateService.initialized)
            StateService.set("nightLightTemperature", root.temperature);
        if (root.desiredActive)
            applyTemperature(root.temperature);
    }

    function setTemperatureFromNormalized(value) {
        setTemperature(minTemperature + Math.max(0, Math.min(1, value)) * (maxTemperature - minTemperature));
    }

    function applyTemperature(value) {
        const next = clampTemperature(value);
        // gammastep must stay resident to hold the exclusive wlr-gamma-control
        // ramp, so a temperature change restarts it. The latest value wins
        // while a restart is in flight.
        root.active = root.desiredActive && next < root.maxTemperature - 50;
        if (root.restarting) {
            root.pendingTemperature = next;
            return;
        }
        if (gammastepProcess.running) {
            root.restarting = true;
            root.pendingTemperature = next;
            gammastepProcess.running = false;
            return;
        }
        startGammastep(next);
    }

    function startGammastep(temp) {
        root.requestedTemperature = temp;
        root.available = true;
        gammastepProcess.command = ["gammastep", "-m", "wayland", "-O", String(temp)];
        gammastepProcess.running = true;
    }

    function toggle() {
        root.desiredActive = !root.desiredActive;
        applyTemperature(root.desiredActive ? root.temperature : maxTemperature);
    }

    function restoreState() {
        if (restored || !StateService.initialized)
            return;
        restored = true;
        temperature = clampTemperature(StateService.get("nightLightTemperature", temperature));
        desiredActive = StateService.get("nightLight", false);
        applyTemperature(desiredActive ? temperature : maxTemperature);
    }

    Process {
        id: gammastepProcess
        stdout: StdioCollector { id: gammastepOutput }
        stderr: StdioCollector { id: gammastepError }
        onExited: exitCode => {
            if (root.shuttingDown)
                return;
            if (root.restarting) {
                root.restarting = false;
                const next = root.pendingTemperature >= 0 ? root.pendingTemperature : root.requestedTemperature;
                root.pendingTemperature = -1;
                Qt.callLater(() => root.startGammastep(next));
                return;
            }
            // Spontaneous exit: failed to bind gamma control or crashed.
            if (exitCode !== 0) {
                root.lastError = gammastepError.text.trim() || "Could not change display temperature";
                root.available = false;
                root.active = false;
                root.desiredActive = false;
                console.warn("Night Light:", root.lastError);
            } else {
                root.lastError = "";
            }
        }
    }

    Connections {
        target: StateService
        function onStateLoaded() { root.restoreState(); }
    }

    Component.onCompleted: Qt.callLater(root.restoreState)
    Component.onDestruction: {
        root.shuttingDown = true;
        gammastepProcess.running = false;
    }
}
