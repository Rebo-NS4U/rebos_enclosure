import QtQuick
import Quickshell
import Quickshell.Wayland._BackgroundEffect
import qs.modules.widgets.dashboard.controls
import qs.modules.components
import qs.modules.globals
import qs.modules.services
import qs.modules.theme
import qs.config

FloatingWindow {
    id: settingsWindow

    BackgroundEffect.blurRegion: Styling.orbit && DesktopLiquidGlass.orbitActive ? settingsBlur : null
    BlurRegion {
        id: settingsBlur
        target: settingsContentLoader.item
    }

    implicitWidth: 1100
    implicitHeight: 760
    title: "rebos_shell Settings"
    visible: GlobalStates.settingsWindowVisible

    // Center on screen (approximate, since FloatingWindow usually centers by default or relies on WM)
    // We can't easily force center without screen geometry, but WM usually handles it.

    color: "transparent"

    function screenByName(name) {
        if (!name) return null;

        for (let i = 0; i < Quickshell.screens.length; i++) {
            if (Quickshell.screens[i].name === name) {
                return Quickshell.screens[i];
            }
        }

        return null;
    }

    function preparePlacement() {
        const targetScreen = screenByName(GlobalStates.settingsTargetScreenName || NiriService.focusedMonitor?.name || "");
        if (targetScreen) {
            settingsWindow.screen = targetScreen;
        }

        placementTimer.attempts = 0;
        placementTimer.restart();
    }

    function placeOnTargetWorkspace() {
        const targetWorkspace = GlobalStates.settingsTargetWorkspaceId || NiriService.focusedMonitor?.activeWorkspace?.id || NiriService.focusedWorkspace?.id || 0;
        if (!targetWorkspace) return false;

        const clients = NiriService.clients.values || [];
        for (let i = 0; i < clients.length; i++) {
            const client = clients[i];
            if (client.title === settingsWindow.title) {
                if (client.workspace?.id !== targetWorkspace) {
                    NiriService.moveWindowToWorkspace(client.id, targetWorkspace, false);
                }
                NiriService.focusWindow(client.id);
                return true;
            }
        }

        return false;
    }

    Timer {
        id: placementTimer
        interval: 100
        repeat: true
        property int attempts: 0
        onTriggered: {
            attempts++;
            if (!settingsWindow.visible || settingsWindow.placeOnTargetWorkspace() || attempts >= 20) {
                stop();
            }
        }
    }

    // Construct settings controls only while the window is open.
    Loader {
        id: settingsContentLoader
        objectName: "settingsContentLoader"
        anchors.fill: parent
        active: settingsWindow.visible
        sourceComponent: StyledRect {
            variant: "bg"
            radius: Config.roundness
            SettingsTab {
                anchors.fill: parent
                anchors.margins: 16
            }
        }
    }

    // Screen placement can temporarily unmap the native window. Only an
    // actual close request should change the state controlling visibility.
    onClosed: GlobalStates.settingsWindowVisible = false

    onVisibleChanged: {
        if (visible)
            Qt.callLater(settingsWindow.preparePlacement);
    }
}
