import QtQuick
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
    readonly property bool canSwitch: Ai.activeSession.sessionReady && !Ai.activeSession.isBusy && !Ai.activeSession.switchingSessionModel
    readonly property var filteredModels: {
        const query = search.text.trim().toLowerCase();
        const seen = new Set();
        return Ai.activeSession.sessionModels.filter(choice => {
            const id = String(choice.modelId || "");
            const key = id.replace(/^chatgpt\//, "").toLowerCase();
            if (seen.has(key)) return false;
            seen.add(key);
            return !query || ((choice.name || "") + " " + id + " " + (choice.description || "")).toLowerCase().includes(query);
        });
    }
    onVisibleChanged: { if (!visible) expanded = false; }

    Button {
        id: toggle
        objectName: "assistantModelButton"
        Layout.fillWidth: true
        Layout.preferredHeight: 42
        padding: 10
        hoverEnabled: true
        Accessible.name: "Choose AI model: " + Ai.activeSession.sessionModelName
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
                text: "MODEL"
                font.pixelSize: Styling.fontSize(-3)
                font.weight: Font.Medium
                font.letterSpacing: 1.2
                color: Colors.outline
            }
            StyledText {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: Ai.activeSession.switchingSessionModel ? "Switching…" : Ai.activeSession.sessionModelName
                font.pixelSize: Styling.fontSize(-1)
                font.weight: Font.DemiBold
                color: Colors.overSurface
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
            tooltipText: "Choose the model for this conversation"
        }
        onClicked: {
            root.expanded = !root.expanded;
            if (root.expanded) search.text = "";
        }
    }

    StyledRect {
        Layout.fillWidth: true
        implicitHeight: choices.implicitHeight + 24
        visible: root.expanded
        variant: "internalbg"
        radius: Styling.radius(8)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.primary, 0.12)
        ColumnLayout {
            id: choices
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 12
            spacing: 10
            StyledText {
                Layout.fillWidth: true
                text: Ai.activeSession.isBusy ? "You can change models after this reply finishes."
                    : Ai.activeSession.switchingSessionModel ? "Applying your selection…"
                    : "Choose a model for your next message"
                wrapMode: Text.WordWrap
                font.pixelSize: Styling.fontSize(-2)
                color: Colors.outline
            }
            StyledRect {
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                visible: Ai.activeSession.sessionModels.length > 0
                variant: "common"
                radius: Styling.radius(4)
                border.width: Config.controlBorderWidth
                border.color: Qt.alpha(Colors.primary, search.activeFocus ? 0.7 : search.hovered ? 0.35 : 0.18)
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 10
                    anchors.rightMargin: 6
                    spacing: 6
                    StyledText {
                        Layout.alignment: Qt.AlignVCenter
                        text: "⌕"
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(1)
                    }
                    TextField {
                        id: search
                        objectName: "assistantModelSearch"
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        padding: 0
                        verticalAlignment: TextInput.AlignVCenter
                        Accessible.name: "Search models"
                        placeholderText: "Search models…"
                        color: Colors.overSurface
                        placeholderTextColor: Colors.outline
                        font.family: Config.theme.font
                        font.pixelSize: Styling.fontSize(-1)
                        selectByMouse: true
                        background: null
                        Keys.onEscapePressed: root.expanded = false
                    }
                    Button {
                        id: clearSearch
                        Layout.preferredWidth: 28
                        Layout.preferredHeight: 28
                        Layout.alignment: Qt.AlignVCenter
                        visible: search.text.length > 0
                        padding: 0
                        hoverEnabled: true
                        Accessible.name: "Clear model search"
                        contentItem: StyledText {
                            text: "×"
                            color: clearSearch.hovered || clearSearch.visualFocus ? Colors.primary : Colors.outline
                            font.pixelSize: Styling.fontSize(1)
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                        }
                        background: StyledRect {
                            variant: clearSearch.hovered || clearSearch.visualFocus ? "focus" : "transparent"
                            radius: Styling.radius(4)
                            border.width: clearSearch.visualFocus ? Config.controlBorderWidth : 0
                            border.color: Colors.primary
                        }
                        StyledToolTip {
                            show: clearSearch.hovered
                            tooltipText: "Clear model search"
                        }
                        onClicked: {
                            search.text = "";
                            search.forceActiveFocus();
                        }
                    }
                }
            }
            ListView {
                id: modelList
                objectName: "assistantModelList"
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(220, contentHeight)
                clip: true
                spacing: 4
                model: root.filteredModels
                ScrollBar.vertical: ScrollBar {}
                delegate: Button {
                    id: modelButton
                    required property var modelData
                    width: modelList.width
                    height: Math.max(40, modelTexts.implicitHeight + 20)
                    padding: 10
                    hoverEnabled: true
                    enabled: root.canSwitch
                    opacity: enabled ? 1 : 0.45
                    readonly property bool selected: modelData.modelId === Ai.activeSession.currentSessionModelId
                    Accessible.name: (modelData.name || modelData.modelId) + (selected ? ", current model" : "")
                    background: StyledRect {
                        variant: modelButton.selected || modelButton.down ? "focus" : modelButton.hovered || modelButton.visualFocus ? "common" : "transparent"
                        radius: Styling.radius(4)
                        border.width: modelButton.selected || modelButton.visualFocus ? Config.controlBorderWidth : 0
                        border.color: Qt.alpha(Colors.primary, modelButton.visualFocus && !modelButton.selected ? 0.85 : 0.4)
                    }
                    contentItem: RowLayout {
                        spacing: 8
                        ColumnLayout {
                            id: modelTexts
                            Layout.fillWidth: true
                            Layout.alignment: Qt.AlignVCenter
                            spacing: 3
                            StyledText {
                                Layout.fillWidth: true
                                text: modelButton.modelData.name || modelButton.modelData.modelId
                                font.pixelSize: Styling.fontSize(-1)
                                font.weight: modelButton.selected ? Font.DemiBold : Font.Medium
                                color: Colors.overSurface
                                elide: Text.ElideRight
                            }
                            StyledText {
                                Layout.fillWidth: true
                                visible: text.length > 0
                                text: modelButton.modelData.description || ""
                                font.pixelSize: Styling.fontSize(-3)
                                color: Colors.outline
                                wrapMode: Text.WordWrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                        StyledText {
                            Layout.preferredWidth: 16
                            Layout.alignment: Qt.AlignVCenter
                            text: modelButton.selected ? "✓" : ""
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(1)
                            horizontalAlignment: Text.AlignHCenter
                        }
                    }
                    onClicked: {
                        if (selected) root.expanded = false;
                        else Ai.activeSession.setSessionModel(modelData.modelId);
                    }
                }
            }
            StyledText {
                Layout.fillWidth: true
                Layout.topMargin: 4
                Layout.bottomMargin: 4
                visible: root.filteredModels.length === 0
                text: Ai.activeSession.sessionModels.length > 0 ? "No models match. Try another search."
                    : !Ai.activeSession.sessionReady ? "Connect to load your available models."
                    : "This agent does not offer model choices."
                font.pixelSize: Styling.fontSize(-2)
                color: Colors.outline
                wrapMode: Text.WordWrap
            }
            Button {
                id: loadModels
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                visible: !Ai.activeSession.sessionReady
                enabled: !Ai.activeSession.isBusy && !Ai.activeSession.statusText
                opacity: enabled ? 1 : 0.45
                padding: 10
                hoverEnabled: true
                text: Ai.activeSession.statusText || "Load models"
                Accessible.name: text
                contentItem: StyledText {
                    text: loadModels.text
                    color: Colors.overSurface
                    font.pixelSize: Styling.fontSize(-1)
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                }
                background: StyledRect {
                    variant: loadModels.hovered || loadModels.visualFocus ? "focus" : "common"
                    radius: Styling.radius(4)
                    border.width: Config.controlBorderWidth
                    border.color: Qt.alpha(Colors.primary, loadModels.visualFocus ? 0.9 : loadModels.hovered ? 0.5 : 0.18)
                }
                onClicked: Ai.activeSession.ensureConnection({
                    kind: Ai.activeSession.currentSessionId ? "load" : "new",
                    sessionId: Ai.activeSession.currentSessionId,
                    cwd: Ai.activeSession.currentChatCwd
                })
            }
            StyledText {
                Layout.fillWidth: true
                visible: Ai.activeSession.modelSwitchError.length > 0
                text: Ai.activeSession.modelSwitchError
                color: Colors.error
                font.pixelSize: Styling.fontSize(-2)
                wrapMode: Text.WordWrap
            }
        }
    }
    Connections {
        target: Ai.activeSession
        function onSwitchingSessionModelChanged() {
            if (!Ai.activeSession.switchingSessionModel && !Ai.activeSession.modelSwitchError) root.expanded = false;
        }
    }
}
