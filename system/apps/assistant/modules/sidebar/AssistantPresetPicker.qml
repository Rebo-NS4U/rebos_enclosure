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
    spacing: 8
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
        Layout.preferredHeight: 42
        padding: 10
        hoverEnabled: true
        Accessible.name: "Choose an efficient Assistant mode"
        background: StyledRect {
            variant: toggle.hovered || toggle.visualFocus || root.expanded ? "focus" : "internalbg"
            radius: Styling.radius(8)
            border.color: Qt.alpha(Colors.primary, toggle.visualFocus ? 0.9 : toggle.hovered || root.expanded ? 0.5 : 0.2)
            border.width: Config.controlBorderWidth
        }
        contentItem: RowLayout {
            spacing: 8
            StyledText {
                Layout.alignment: Qt.AlignVCenter
                text: "PROFILE"
                color: Colors.outline
                font.pixelSize: Styling.fontSize(-3)
                font.weight: Font.Medium
                font.letterSpacing: 1.2
            }
            StyledText {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: root.session.switchingCodexPreset ? "Applying…" : root.session.codexPresetName
                elide: Text.ElideRight
                color: Colors.overSurface
                font.pixelSize: Styling.fontSize(-1)
                font.weight: Font.DemiBold
            }
            StyledText {
                Layout.preferredWidth: 16
                Layout.alignment: Qt.AlignVCenter
                text: "▾"
                color: Colors.primary
                font.pixelSize: Styling.fontSize(2)
                horizontalAlignment: Text.AlignHCenter
                rotation: root.expanded ? 180 : 0
                transformOrigin: Item.Center
                Behavior on rotation {
                    enabled: Config.animDuration > 0
                    NumberAnimation {
                        duration: Motion.feedback
                        easing.type: Motion.feedbackCurve
                    }
                }
            }
        }
        StyledToolTip {
            show: toggle.hovered
            tooltipText: "Choose a Dweebo profile: Do, Deep, Symphony, Light, Quick or Know"
        }
        onClicked: root.expanded = !root.expanded
    }

    StyledRect {
        Layout.fillWidth: true
        implicitHeight: Math.min(choices.implicitHeight + 24, root.Window.window ? Math.max(160, Math.min(330, root.Window.window.height * 0.4)) : 330)
        visible: root.expanded
        variant: "internalbg"
        radius: Styling.radius(8)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.primary, 0.12)
        Flickable {
            anchors.fill: parent
            anchors.margins: 12
            contentWidth: width
            contentHeight: choices.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            ColumnLayout {
                id: choices
                width: parent.width
                spacing: 4
                StyledText {
                    Layout.fillWidth: true
                    Layout.bottomMargin: 6
                    text: "Choose a mode for this chat. Model and reasoning changes are confirmed before sending. The selected profile guides subsequent turns. Start a new chat for unrelated work. Token Optimizer status is unavailable here."
                    wrapMode: Text.WordWrap
                    color: Colors.outline
                    font.pixelSize: Styling.fontSize(-2)
                }
                Repeater {
                    model: root.session.codexPresets
                    delegate: Button {
                        id: choice
                        required property var modelData
                        objectName: "assistantCodexMode_" + modelData.id
                        Layout.fillWidth: true
                        implicitHeight: Math.max(40, labels.implicitHeight + 20)
                        padding: 10
                        hoverEnabled: true
                        enabled: !root.session.isBusy && !root.session.switchingSessionModel
                        opacity: enabled ? 1 : 0.45
                        readonly property bool selected: root.session.codexPreset === modelData.id
                        Accessible.name: modelData.name + ". " + modelData.description
                        background: StyledRect {
                            variant: choice.selected || choice.down ? "focus" : choice.hovered || choice.visualFocus ? "common" : "transparent"
                            radius: Styling.radius(4)
                            border.width: choice.selected || choice.visualFocus ? Config.controlBorderWidth : 0
                            border.color: Qt.alpha(Colors.primary, choice.visualFocus && !choice.selected ? 0.85 : 0.4)
                        }
                        contentItem: RowLayout {
                            spacing: 8
                            ColumnLayout {
                                id: labels
                                Layout.fillWidth: true
                                Layout.alignment: Qt.AlignVCenter
                                spacing: 3
                                StyledText {
                                    Layout.fillWidth: true
                                    text: choice.modelData.name
                                    color: Colors.overSurface
                                    font.pixelSize: Styling.fontSize(-1)
                                    font.weight: choice.selected ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: choice.modelData.model + " · " + choice.modelData.effort + " reasoning"
                                    color: Colors.outline
                                    font.pixelSize: Styling.fontSize(-3)
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: choice.modelData.description
                                    color: Colors.outline
                                    wrapMode: Text.WordWrap
                                    font.pixelSize: Styling.fontSize(-3)
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                            }
                            StyledText {
                                Layout.preferredWidth: 16
                                Layout.alignment: Qt.AlignVCenter
                                text: choice.selected ? "✓" : ""
                                color: Colors.primary
                                font.pixelSize: Styling.fontSize(1)
                                horizontalAlignment: Text.AlignHCenter
                            }
                        }
                        onClicked: root.session.setCodexPreset(modelData.id)
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    Layout.topMargin: 6
                    visible: root.session.codexPresetError.length > 0
                    text: root.session.codexPresetError
                    color: Colors.error
                    wrapMode: Text.WordWrap
                    font.pixelSize: Styling.fontSize(-2)
                }
            }
        }
    }
}
