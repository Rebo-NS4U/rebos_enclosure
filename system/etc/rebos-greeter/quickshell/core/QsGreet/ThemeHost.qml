import QtQuick
import Quickshell
import QsGreet

// Load only the window type supported by the greeter compositor. Keeping the
// layer-shell host in its own QML file lets Cage start without that backend.
Scope {
    id: root

    property var targetScreen: null
    property var windowComponent: null
    property var windowHost: null

    function createWindowHost(): void {
        if (!root.windowComponent || root.windowHost)
            return;
        if (root.windowComponent.status === Component.Error) {
            console.warn("QsGreet: could not load window host:", root.windowComponent.errorString());
            return;
        }
        if (root.windowComponent.status !== Component.Ready)
            return;
        root.windowHost = root.windowComponent.createObject(root, { targetScreen: root.targetScreen });
    }

    Component.onCompleted: {
        const file = GreeterConfig.windowMode === "layer" ? "LayerWindowHost.qml" : "FloatingWindowHost.qml";
        root.windowComponent = Qt.createComponent(Qt.resolvedUrl(file));
        root.windowComponent.statusChanged.connect(root.createWindowHost);
        root.createWindowHost();
    }
}
