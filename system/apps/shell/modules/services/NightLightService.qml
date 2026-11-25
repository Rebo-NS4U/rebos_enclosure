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
        if (applyProcess.running) {
            root.pendingTemperature = next;
            return;
        }
        root.pendingTemperature = -1;
        root.requestedTemperature = next;
        // gammastep one-shot applies the color temperature and exits; 6500K is neutral.
        applyProcess.command = ["gammastep", "-m", "wayland", "-O", String(next)];
        applyProcess.running = true;
    }

    function toggle() {
        root.desiredActive = !root.desiredActive;
        applyTemperature(root.desiredActive ? root.temperature : maxTemperature);
    }

    function continuePending() {
        if (root.pendingTemperature >= 0) {
            const next = root.pendingTemperature;
            root.pendingTemperature = -1;
            Qt.callLater(() => root.applyTemperature(next));
        }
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
        id: applyProcess
        stderr: StdioCollector { id: applyError }
        onExited: exitCode => {
            if (exitCode !== 0) {
                root.lastError = applyError.text.trim() || "Could not change display temperature";
                root.available = false;
                root.active = false;
                root.desiredActive = root.active;
                console.warn("Night Light:", root.lastError);
            } else {
                root.lastError = "";
                root.available = true;
                root.active = root.requestedTemperature < root.maxTemperature - 50;
            }
            root.continuePending();
        }
    }

    Connections {
        target: StateService
        function onStateLoaded() { root.restoreState(); }
    }

    Component.onCompleted: Qt.callLater(root.restoreState)
}
