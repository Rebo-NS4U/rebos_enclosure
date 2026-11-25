import QtQuick
import QtQuick.Window
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.components
import qs.modules.services
import qs.modules.theme
import qs.config

ColumnLayout {
    id: root
    spacing: 6
    property bool expanded: false
    readonly property var session: Ai.activeSession
    onSessionChanged: expanded = false
    onVisibleChanged: {
        if (!visible)
            expanded = false;
    }

    Button {
        id: toggle
        objectName: "assistantPresetButton"
        Layout.fillWidth: true
        Layout.preferredHeight: 38
        padding: 10
        Accessible.name: "Choose an efficient Assistant mode"
        background: StyledRect {
            variant: toggle.hovered || root.expanded ? "focus" : "internalbg"
            radius: Styling.radius(8)
        }
        contentItem: RowLayout {
            spacing: 8
            StyledText {
                text: "Preset"
                color: Colors.outline
                font.pixelSize: Styling.fontSize(-2)
            }
            StyledText {
                Layout.fillWidth: true
                text: root.session.switchingCodexPreset ? "Applying…" : root.session.codexPresetName
                elide: Text.ElideRight
                color: Colors.overSurface
                font.pixelSize: Styling.fontSize(-1)
                font.weight: Font.DemiBold
            }
            StyledText {
                text: root.expanded ? "▴" : "▾"
                color: Colors.primary
            }
        }
        StyledToolTip {
            show: toggle.hovered
            tooltipText: "Choose dweebo-Do, dweebo-Light, dweebo-Quick or dweebo-Know"
        }
        onClicked: root.expanded = !root.expanded
    }

    StyledRect {
        Layout.fillWidth: true
        implicitHeight: Math.min(choices.implicitHeight + 20, root.Window.window ? Math.max(160, Math.min(330, root.Window.window.height * 0.4)) : 330)
        visible: root.expanded
        variant: "internalbg"
        radius: Styling.radius(8)
        Flickable {
            anchors.fill: parent
            anchors.margins: 10
            contentWidth: width
            contentHeight: choices.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            ColumnLayout {
                id: choices
                width: parent.width
                spacing: 5
                StyledText {
                    Layout.fillWidth: true
                    text: "Choose a mode for this chat. Model and reasoning changes are confirmed before sending. The selected profile guides subsequent turns. Start a new chat for unrelated work. Token Optimizer status is unavailable here."
                    wrapMode: Text.WordWrap
                    color: Colors.outline
                    font.pixelSize: Styling.fontSize(-2)
                }
                Repeater {
                    model: root.session.codexPresets
                    delegate: Button {
                        required property var modelData
                        objectName: "assistantCodexMode_" + modelData.id
                        Layout.fillWidth: true
                        enabled: !root.session.isBusy && !root.session.switchingSessionModel
                        text: modelData.name + (root.session.codexPreset === modelData.id ? "  ✓" : "") + "\n" + modelData.description
                        Accessible.name: text
                        contentItem: StyledText {
                            text: parent.text
                            color: Colors.overSurface
                            wrapMode: Text.WordWrap
                            font.pixelSize: Styling.fontSize(-2)
                        }
                        background: StyledRect {
                            variant: root.session.codexPreset === modelData.id ? "focus" : "common"
                            radius: Styling.radius(4)
                        }
                        onClicked: root.session.setCodexPreset(modelData.id)
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.session.codexPresetError.length > 0
                    text: root.session.codexPresetError
                    color: Colors.overSurface
                    wrapMode: Text.WordWrap
                    font.pixelSize: Styling.fontSize(-2)
                }
            }
        }
    }
}
