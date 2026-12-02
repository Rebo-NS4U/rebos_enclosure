import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.widgets.office

Item {
    id: root

    OfficeWindow {
        id: officeWindow
        currentPath: Quickshell.env("HOME") + "/Documents/"
    }

    IpcHandler {
        target: "office"

        function open(app: string, path: string): void {
            const lower = app.toLowerCase();
            if (lower === "sheets") {
                officeWindow.currentApp = 1;
            } else if (lower === "slides") {
                officeWindow.currentApp = 2;
            } else {
                officeWindow.currentApp = 0;
            }
            if (path !== undefined && path !== null) {
                officeWindow.currentPath = path;
            }
            officeWindow.visible = true;
        }

        function close(): void {
            officeWindow.visible = false;
        }

        function toggle(): void {
            officeWindow.visible = !officeWindow.visible;
        }
    }
}
