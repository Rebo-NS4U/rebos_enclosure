import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.components
import qs.modules.services
import qs.modules.theme
import qs.config

// Session settings an ACP agent exposes besides the model, such as Claude
// Code's permission mode (Manual, Accept edits, Plan…), effort and Fast mode.
ColumnLayout {
    id: root
    spacing: 6
    property bool expanded: false
    readonly property var session: Ai.activeSession
    readonly property var options: session.extraConfigOptions
    readonly property bool autoModelActive: session.autoModel && !session.autoModelOverridden
    readonly property var modeOption: options.find(option => option.id === "mode" || option.category === "mode") || null
    onSessionChanged: expanded = false
    onVisibleChanged: { if (!visible) expanded = false; }

    function choiceName(option) {
        const choice = session.flatConfigChoices(option).find(item => item.value === option.currentValue);
        return choice ? (choice.name || String(choice.value)) : String(option.currentValue || "");
    }

    Button {
        id: toggle
        objectName: "assistantSessionOptionsButton"
        Layout.fillWidth: true
        Layout.preferredHeight: 38
        padding: 10
        Accessible.name: "Session settings" + (root.modeOption ? ", mode " + root.choiceName(root.modeOption) : "")
        background: StyledRect {
            variant: toggle.hovered || root.expanded ? "focus" : "internalbg"
            radius: Styling.radius(8)
        }
        contentItem: RowLayout {
            spacing: 8
            StyledText {
                text: root.modeOption ? "Mode" : root.options.length > 0 ? "Settings"
                    : root.session.autoModelSupported ? "Auto model" : "Settings"
                color: Colors.outline
                font.pixelSize: Styling.fontSize(-2)
            }
            StyledText {
                Layout.fillWidth: true
                text: root.session.pendingConfigOptionId ? "Applying…"
                    : root.modeOption ? root.choiceName(root.modeOption)
                    : root.options.length > 0 ? root.options.map(option => root.choiceName(option)).join(" · ")
                    : root.session.autoModelSupported ? (root.autoModelActive ? "✓ On" : "Off") : ""
                color: Colors.overSurface
                font.pixelSize: Styling.fontSize(-1)
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            StyledText {
                text: root.expanded ? "▴" : "▾"
                color: Colors.primary
                font.pixelSize: Styling.fontSize(2)
            }
        }
        StyledToolTip {
            show: toggle.hovered
            tooltipText: "Permission mode, effort and other settings for this session"
        }
        onClicked: root.expanded = !root.expanded
    }

    StyledRect {
        Layout.fillWidth: true
        implicitHeight: groups.implicitHeight + 20
        visible: root.expanded
        variant: "internalbg"
        radius: Styling.radius(8)
        ColumnLayout {
            id: groups
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 10
            spacing: 10
            ColumnLayout {
                id: autoModelGroup
                Layout.fillWidth: true
                visible: root.session.autoModelSupported
                spacing: 4
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StyledText {
                        Layout.fillWidth: true
                        text: "Auto model"
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-2)
                        font.weight: Font.DemiBold
                    }
                    Button {
                        id: autoModelChoice
                        readonly property bool selected: root.autoModelActive
                        padding: 8
                        Accessible.name: "Auto model, " + (selected ? "on" : "off")
                            + (root.session.autoModelOverridden ? ", manual override" : "")
                        background: StyledRect {
                            variant: autoModelChoice.selected ? "focus"
                                : autoModelChoice.hovered || autoModelChoice.visualFocus ? "common" : "transparent"
                            radius: Styling.radius(4)
                            border.width: autoModelChoice.selected ? Config.controlBorderWidth : 0
                            border.color: Qt.alpha(Colors.primary, 0.4)
                        }
                        contentItem: StyledText {
                            text: autoModelChoice.selected ? "✓ On" : "Off"
                            color: autoModelChoice.selected ? Colors.primary : Colors.overSurface
                            font.pixelSize: Styling.fontSize(-2)
                            opacity: autoModelChoice.enabled ? 1 : 0.5
                        }
                        StyledToolTip {
                            show: autoModelChoice.hovered
                            tooltipText: "Pick the model per prompt to save subscription quota; a manual model pick turns it off for this session"
                        }
                        onClicked: {
                            const enabled = !selected;
                            Config.setAiAutoModel(root.session.currentAgentId, enabled);
                            root.session.autoModel = enabled;
                            if (enabled) root.session.autoModelOverridden = false;
                        }
                    }
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.session.autoModelOverridden
                    text: "Manual override — turn on to resume"
                    color: Colors.outline
                    font.pixelSize: Styling.fontSize(-3)
                    elide: Text.ElideRight
                }
                StyledText {
                    Layout.fillWidth: true
                    visible: root.session.autoModelDecision.length > 0
                    text: root.session.autoModelDecision
                    color: Colors.outline
                    font.pixelSize: Styling.fontSize(-3)
                    elide: Text.ElideRight
                    maximumLineCount: 1
                }
            }
            Repeater {
                model: root.options
                delegate: ColumnLayout {
                    id: group
                    required property var modelData
                    readonly property bool isMode: modelData.id === "mode" || modelData.category === "mode"
                    Layout.fillWidth: true
                    spacing: 4
                    StyledText {
                        Layout.fillWidth: true
                        text: group.modelData.name || group.modelData.id
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-2)
                        font.weight: Font.DemiBold
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: root.session.flatConfigChoices(group.modelData)
                            delegate: Button {
                                id: choice
                                required property var modelData
                                readonly property bool selected: modelData.value === group.modelData.currentValue
                                // Claude Code accepts a mode change mid-turn; other settings wait.
                                enabled: root.session.sessionReady && !root.session.pendingConfigOptionId
                                    && (group.isMode || !root.session.isBusy)
                                padding: 8
                                Accessible.name: (modelData.name || modelData.value) + (selected ? ", selected" : "")
                                background: StyledRect {
                                    variant: choice.selected ? "focus" : choice.hovered ? "common" : "transparent"
                                    radius: Styling.radius(4)
                                    border.width: choice.selected ? Config.controlBorderWidth : 0
                                    border.color: Qt.alpha(Colors.primary, 0.4)
                                }
                                contentItem: StyledText {
                                    text: (choice.selected ? "✓ " : "") + (choice.modelData.name || String(choice.modelData.value))
                                    color: choice.selected ? Colors.primary : Colors.overSurface
                                    font.pixelSize: Styling.fontSize(-2)
                                    opacity: choice.enabled ? 1 : 0.5
                                }
                                StyledToolTip {
                                    show: choice.hovered && !!choice.modelData.description
                                    tooltipText: choice.modelData.description || ""
                                }
                                onClicked: {
                                    if (!selected) root.session.setSessionConfigOption(group.modelData.id, modelData.value);
                                }
                            }
                        }
                    }
                }
            }
            StyledText {
                Layout.fillWidth: true
                visible: root.session.configOptionError.length > 0
                text: root.session.configOptionError
                color: Colors.error
                font.pixelSize: Styling.fontSize(-2)
                wrapMode: Text.WordWrap
            }
        }
    }
}
