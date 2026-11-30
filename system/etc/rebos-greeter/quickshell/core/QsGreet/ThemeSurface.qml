import QtQuick
import QsGreet

FocusScope {
    id: root
    focus: true
    property string failureReason: ""
    readonly property bool failed: root.failureReason.length > 0

    function fail(reason: string): void {
        if (root.failed)
            return;
        console.warn(`QsGreet: falling back to built-in login: ${reason}`);
        root.failureReason = reason;
    }

    Component.onCompleted: {
        if (GreeterConfig.themeMain.length === 0)
            root.fail("no theme configured");
    }

    Loader {
        id: themeLoader
        anchors.fill: parent
        focus: !root.failed
        active: !root.failed && GreeterConfig.themeMain.length > 0
        source: GreeterConfig.themeMain

        onStatusChanged: {
            if (status === Loader.Error)
                root.fail(`theme '${GreeterConfig.theme}' failed to load`);
            else if (status === Loader.Ready)
                watchdog.restart();
        }

        onLoaded: {
            if (item && item.forceActiveFocus)
                item.forceActiveFocus();
        }
    }

    Connections {
        target: themeLoader.item
        ignoreUnknownSignals: true
        function onThemeErrorChanged(): void {
            const message = themeLoader.item.themeError;
            if (message && message.length > 0)
                root.fail(message);
        }
    }

    Loader {
        anchors.fill: parent
        active: root.failed
        focus: root.failed
        sourceComponent: FallbackLogin {
            reason: root.failureReason
        }
    }

    Timer {
        id: watchdog
        interval: Math.max(1, GreeterConfig.themeWatchdogSeconds) * 1000
        running: GreeterConfig.themeWatchdogSeconds > 0 && !root.failed
        repeat: false
        onTriggered: {
            const item = themeLoader.item;
            if (!item)
                root.fail("theme produced no item");
            else if (item.width <= 0 || item.height <= 0)
                root.fail("theme drew nothing");
        }
    }
}
