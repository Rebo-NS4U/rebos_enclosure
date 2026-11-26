pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Widgets
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.theme
import ".."

Item {
    id: root
    required property string outputName
    signal openPanel(string mode)
    readonly property alias leftIsland: workspaces
    readonly property alias centerIsland: dock
    readonly property alias rightIsland: controls
    readonly property var windows: NiriService.clients.values.filter(w => w.output === outputName)
    readonly property var apps: [...new Set([...Config.bar.nebulaPins, ...windows.map(w => w.appId).filter(Boolean)])]
    readonly property int cell: Math.max(1, Math.min(height - 4, Math.floor((width - 32) / 9)))

    component Button: Rectangle {
        id: button
        required property string label
        property string glyph: ""
        property string appIcon: ""
        property bool selected: false
        property bool symbol: true
        signal activated()
        signal alternate()
        width: root.cell
        height: root.cell
        radius: height / 2
        color: selected || pointer.containsMouse ? Colors.primary : "transparent"
        Accessible.role: Accessible.Button
        Accessible.name: label
        Accessible.onPressAction: activated()
        StyledText {
            anchors.centerIn: parent
            visible: !button.appIcon
            text: button.glyph
            font.family: button.symbol ? Icons.font : Config.theme.font
            color: button.selected || pointer.containsMouse ? Colors.overPrimary : Colors.overBackground
        }
        IconImage {
            anchors.centerIn: parent
            implicitSize: Math.round(root.cell * 0.62)
            visible: button.appIcon !== ""
            source: visible ? Quickshell.iconPath(button.appIcon, "application-x-executable") : ""
        }
        MouseArea {
            id: pointer
            anchors.fill: parent
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: event => event.button === Qt.RightButton ? button.alternate() : button.activated()
        }
    }

    component Pill: StyledRect {
        variant: "bg"
        height: root.cell + 4
        radius: height / 2
        enableShadow: false
        clip: true
    }

    Pill {
        id: workspaces
        x: 4
        width: Math.min(workspaceList.contentWidth + 4, root.width / 3 - 8)
        ListView {
            id: workspaceList
            anchors.fill: parent
            anchors.margins: 2
            orientation: ListView.Horizontal
            model: NiriService.workspacesForOutput(root.outputName)
            delegate: Button {
                required property var modelData
                label: "Workspace " + modelData.name
                glyph: String(modelData.idx)
                symbol: false
                selected: modelData.active
                onActivated: NiriService.focusWorkspace(modelData.id)
            }
        }
    }
    Pill {
        id: dock
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min((root.apps.length + 1) * root.cell + 4, root.width / 3 - 8)
        ListView {
            id: appList
            anchors.fill: parent
            anchors.margins: 2
            orientation: ListView.Horizontal
            model: root.apps
            header: Button {
                label: "Applications"
                glyph: Icons.apps
                onActivated: root.openPanel("apps")
            }
            delegate: Button {
                required property string modelData
                readonly property var entry: DesktopEntries.byId(modelData)
                readonly property var clients: root.windows.filter(w => w.appId === modelData)
                label: entry?.name || modelData
                appIcon: entry?.icon || modelData
                selected: clients.some(w => w.is_focused)
                onActivated: {
                    if (clients.length) {
                        const next = (clients.findIndex(w => w.is_focused) + 1) % clients.length;
                        NiriService.focusWindow(clients[next].id);
                    } else {
                        entry?.execute();
                    }
                }
                onAlternate: {
                    const pins = Config.bar.nebulaPins;
                    if (pins.includes(modelData))
                        Config.bar.nebulaPins = pins.filter(app => app !== modelData);
                    else if (entry)
                        Config.bar.nebulaPins = [...pins, modelData];
                }
            }
        }
    }
    Pill {
        id: controls
        anchors.right: parent.right
        anchors.rightMargin: 4
        width: actions.width + 4
        Row {
            id: actions
            anchors.centerIn: parent
            AudioBatteryIndicator {
                height: root.cell
                onActivated: root.openPanel("devices")
            }
            ConnectivityButtons {
                buttonHeight: root.cell
                onOpenPanel: mode => root.openPanel(mode)
            }
            Button { label: "Settings"; glyph: Icons.gear; onActivated: GlobalShortcuts.run("settings") }
            Button { label: "Power menu"; glyph: Icons.power; onActivated: Visibilities.togglePowerMenuForActive(root.outputName) }
        }
    }
}
