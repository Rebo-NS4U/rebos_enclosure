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
    spacing: 8
    property bool expanded: false
    readonly property var session: Ai.activeSession
    readonly property var options: session.extraConfigOptions
    readonly property bool autoModelActive: session.autoModel && !session.autoModelOverridden
    readonly property var modeOption: options.find(option => option.id === "mode" || option.category === "mode") || null
    onSessionChanged: expanded = false
    Keys.onEscapePressed: expanded = false
    onVisibleChanged: { if (!visible) expanded = false; }

    function choiceName(option) {
        const choice = session.flatConfigChoices(option).find(item => item.value === option.currentValue);
        return choice ? (choice.name || String(choice.value)) : String(option.currentValue || "");
    }

    Button {
        id: toggle
        objectName: "assistantSessionOptionsButton"
        Layout.fillWidth: true
        Layout.preferredHeight: 42
        padding: 10
        hoverEnabled: true
        Accessible.name: "Session settings" + (root.modeOption ? ", mode " + root.choiceName(root.modeOption)
            : root.session.isPlannerOpenCode ? ", planner " + root.session.plannerName : "")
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
                text: root.modeOption ? "Mode"
                    : root.session.isPlannerOpenCode ? "Planner · " + root.session.plannerName
                    : root.options.length > 0 ? "Settings"
                    : root.session.autoModelSupported ? "Auto model" : "Settings"
                color: Colors.outline
                font.pixelSize: Styling.fontSize(-3)
                font.weight: Font.Medium
                font.letterSpacing: 1.2
            }
            StyledText {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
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
            tooltipText: "Permission mode, effort and other settings for this session"
        }
        onClicked: root.expanded = !root.expanded
    }

    StyledRect {
        Layout.fillWidth: true
        implicitHeight: groups.implicitHeight + 24
        visible: root.expanded
        variant: "internalbg"
        radius: Styling.radius(8)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.primary, 0.12)
        ColumnLayout {
            id: groups
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 10
            ColumnLayout {
                id: plannerGroup
                objectName: "assistantPlannerSwitch"
                Layout.fillWidth: true
                visible: root.session.isPlannerOpenCode
                spacing: 6
                StyledText {
                    Layout.fillWidth: true
                    text: "Planner"
                    color: Colors.outline
                    font.pixelSize: Styling.fontSize(-3)
                    font.weight: Font.Medium
                    font.letterSpacing: 1.2
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Repeater {
                        model: ["Claude", "Codex"]
                        delegate: Button {
                            id: plannerChoice
                            required property string modelData
                            readonly property string name: modelData
                            readonly property string plannerId: name === "Codex" ? "codex-opencode" : "claude-opencode"
                            readonly property bool selected: root.session.plannerName === name
                            Layout.fillWidth: true
                            Layout.preferredHeight: 40
                            padding: 10
                            hoverEnabled: true
                            opacity: enabled ? 1 : 0.45
                            Accessible.name: "Planner " + name + (selected ? ", selected" : "")
                            background: StyledRect {
                                variant: plannerChoice.selected || plannerChoice.down ? "focus"
                                    : plannerChoice.hovered || plannerChoice.visualFocus ? "common" : "transparent"
                                radius: Styling.radius(4)
                                border.width: plannerChoice.selected || plannerChoice.visualFocus ? Config.controlBorderWidth : 0
                                border.color: Qt.alpha(Colors.primary, plannerChoice.visualFocus && !plannerChoice.selected ? 0.85 : 0.4)
                            }
                            contentItem: RowLayout {
                                spacing: 8
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.alignment: Qt.AlignVCenter
                                    text: plannerChoice.name
                                    color: Colors.overSurface
                                    font.pixelSize: Styling.fontSize(-1)
                                    font.weight: plannerChoice.selected ? Font.DemiBold : Font.Medium
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    Layout.preferredWidth: 16
                                    Layout.alignment: Qt.AlignVCenter
                                    text: plannerChoice.selected ? "✓" : ""
                                    color: Colors.primary
                                    font.pixelSize: Styling.fontSize(1)
                                    horizontalAlignment: Text.AlignHCenter
                                }
                            }
                            StyledToolTip {
                                show: plannerChoice.hovered
                                tooltipText: "Switching planner starts a new chat with the other model"
                            }
                            onClicked: root.session.setPlanner(plannerId)
                        }
                    }
                }
            }
            ColumnLayout {
                id: autoModelGroup
                Layout.fillWidth: true
                visible: root.session.autoModelSupported
                spacing: 4
                Button {
                    id: autoModelChoice
                    readonly property bool selected: root.autoModelActive
                    Layout.fillWidth: true
                    Layout.preferredHeight: 40
                    padding: 10
                    hoverEnabled: true
                    opacity: enabled ? 1 : 0.45
                    Accessible.name: "Auto model, " + (selected ? "on" : "off")
                        + (root.session.autoModelOverridden ? ", manual override" : "")
                    background: StyledRect {
                        variant: autoModelChoice.selected || autoModelChoice.down ? "focus"
                            : autoModelChoice.hovered || autoModelChoice.visualFocus ? "common" : "transparent"
                        radius: Styling.radius(4)
                        border.width: autoModelChoice.selected || autoModelChoice.visualFocus ? Config.controlBorderWidth : 0
                        border.color: Qt.alpha(Colors.primary, autoModelChoice.visualFocus && !autoModelChoice.selected ? 0.85 : 0.4)
                    }
                    contentItem: RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            text: "Auto model"
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: autoModelChoice.selected ? Font.DemiBold : Font.Medium
                            elide: Text.ElideRight
                        }
                        StyledText {
                            Layout.alignment: Qt.AlignVCenter
                            text: autoModelChoice.selected ? "✓ On" : "Off"
                            color: autoModelChoice.selected ? Colors.primary : Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.Medium
                        }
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
                    spacing: 6
                    StyledText {
                        Layout.fillWidth: true
                        text: group.modelData.name || group.modelData.id
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        font.weight: Font.Medium
                        font.letterSpacing: 1.2
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 4
                        Repeater {
                            model: root.session.flatConfigChoices(group.modelData)
                            delegate: Button {
                                id: choice
                                required property var modelData
                                readonly property bool selected: modelData.value === group.modelData.currentValue
                                Layout.fillWidth: true
                                readonly property string detail: modelData.description || ""
                                Layout.preferredHeight: detail.length > 0 ? 54 : 40
                                // Claude Code accepts a mode change mid-turn; other settings wait.
                                enabled: root.session.sessionReady && !root.session.pendingConfigOptionId
                                    && (group.isMode || !root.session.isBusy)
                                padding: 10
                                hoverEnabled: true
                                opacity: enabled ? 1 : 0.45
                                Accessible.name: (modelData.name || modelData.value) + (selected ? ", selected" : "")
                                background: StyledRect {
                                    variant: choice.selected || choice.down ? "focus"
                                        : choice.hovered || choice.visualFocus ? "common" : "transparent"
                                    radius: Styling.radius(4)
                                    border.width: choice.selected || choice.visualFocus ? Config.controlBorderWidth : 0
                                    border.color: Qt.alpha(Colors.primary, choice.visualFocus && !choice.selected ? 0.85 : 0.4)
                                }
                                contentItem: RowLayout {
                                    spacing: 8
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        Layout.alignment: Qt.AlignVCenter
                                        spacing: 2
                                        StyledText {
                                            Layout.fillWidth: true
                                            text: choice.modelData.name || String(choice.modelData.value)
                                            color: Colors.overSurface
                                            font.pixelSize: Styling.fontSize(-1)
                                            font.weight: choice.selected ? Font.DemiBold : Font.Medium
                                            elide: Text.ElideRight
                                        }
                                        StyledText {
                                            Layout.fillWidth: true
                                            visible: choice.detail.length > 0
                                            text: choice.detail
                                            color: Colors.outline
                                            font.pixelSize: Styling.fontSize(-3)
                                            elide: Text.ElideRight
                                            maximumLineCount: 1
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
                                StyledToolTip {
                                    show: choice.hovered && !!choice.modelData.description
                                    tooltipText: choice.modelData.description || ""
                                }
                                onClicked: {
                                    if (!selected) root.session.setSessionConfigOption(group.modelData.id, modelData.value);
                                    if (group.isMode) root.expanded = false;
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
