import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects
import qs.modules.theme
import qs.config
import qs.modules.services
import qs.modules.components

Popup {
    id: root

    // Older sidebars use this popup for agents; newer ones also pick an ACP model.
    property bool agentSelection: true
    readonly property bool selectingSessionModel: !agentSelection && Ai.activeSession.sessionModels.length > 0

    signal modelSelected(string agentName)

    function selectModel(model) {
        if (selectingSessionModel)
            Ai.activeSession.setSessionModel(model.id);
        else
            Ai.activeSession.setModel(model.name);
        root.modelSelected(model.name);
        root.close();
    }

    // Keep clear air from the sidebar edges so the popup never sits flush.
    readonly property int edgeMargin: 16
    width: Math.min(400, Math.max(240, (parent ? parent.width : 400) - edgeMargin * 2))
    // Height: Header + Search + List (up to 5 * 48 = 240) + Padding
    height: Math.min(contentItem.implicitHeight + padding * 2, (parent ? parent.height : 600) - edgeMargin * 2)
    padding: 12

    // Center in parent with guaranteed edge inset
    x: parent ? Math.max(edgeMargin, (parent.width - width) / 2) : edgeMargin
    y: parent ? Math.max(edgeMargin, (parent.height - height) / 2) : edgeMargin

    modal: true
    focus: true
    closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
    transformOrigin: Item.Center

    onOpened: {
        searchInput.focusInput();
        updateFilteredModels();
    }

    // ACP agents are configured locally; refresh reloads their command bindings.
    Component.onCompleted: {
        if (Ai.activeSession.models.length === 0) {
            Ai.activeSession.fetchAvailableModels();
        }
    }

    property int selectedIndex: -1  // Start with no selection like App Launcher
    property var filteredModels: []

    function getProviderIcon(provider) {
        if (!provider)
            return "";
        let p = provider.toLowerCase();
        let path = "../../assets/aiproviders/";

        if (p.includes("google") || p.includes("gemini"))
            return path + "google.svg";
        if (p.includes("openai") || p.includes("gpt"))
            return path + "openai.svg";
        if (p.includes("mistral"))
            return path + "mistral.svg";
        if (p.includes("anthropic") || p.includes("claude"))
            return path + "anthropic.svg";
        if (p.includes("deepseek"))
            return path + "deepseek.svg";
        if (p.includes("ollama"))
            return path + "ollama.svg";
        if (p.includes("opencode"))
            return path + "opencode.svg";
        if (p.includes("openrouter"))
            return path + "openrouter.svg";
        if (p.includes("github"))
            return path + "github.svg";
        if (p.includes("perplexity"))
            return path + "perplexity.svg";
        if (p.includes("groq"))
            return path + "groq.svg";
        if (p.includes("xai"))
            return path + "xai.svg";
        if (p.includes("lmstudio") || p.includes("lm_studio"))
            return path + "lmstudio.svg";

        return "";
    }

    function updateFilteredModels() {
        let text = searchInput.text.toLowerCase();
        let allModels = [];
        if (selectingSessionModel) {
            allModels = Ai.activeSession.sessionModels.map(model => ({
                id: model.modelId, name: model.name || model.modelId,
                description: model.description || ""
            }));
        } else {
            allModels = Array.from(Ai.activeSession.models);
        }

        if (text.trim() === "") {
            filteredModels = allModels;
        } else {
            filteredModels = allModels.filter(m => {
                let name = m && m.name ? m.name.toLowerCase() : "";
                let id = m && m.id ? m.id.toLowerCase() : "";
                let description = m && m.description ? m.description.toLowerCase() : "";
                return name.includes(text) || id.includes(text) || description.includes(text);
            });
        }

        // Reset selection if out of bounds
        if (selectedIndex >= filteredModels.length) {
            selectedIndex = Math.max(0, filteredModels.length - 1);
        }

        // Reset selection to -1 (no selection) when filter changes
        selectedIndex = -1;
        modelList.currentIndex = -1;
    }

    Overlay.modal: Rectangle {
        color: Qt.alpha(Colors.background, 0.56)
    }

    background: StyledRect {
        variant: "popup"
        radius: Styling.radius(8)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.primary, 0.18)
    }

    enter: Transition {
        enabled: Config.animDuration > 0
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "opacity"
                from: 0
                to: 1
                duration: Math.min(150, Motion.enter)
                easing.type: Motion.enterCurve
            }
            NumberAnimation {
                target: root
                property: "scale"
                from: 0.96
                to: 1
                duration: Math.min(150, Motion.enter)
                easing.type: Motion.enterCurve
            }
        }
    }

    exit: Transition {
        enabled: Config.animDuration > 0
        ParallelAnimation {
            NumberAnimation {
                target: root
                property: "opacity"
                from: 1
                to: 0
                duration: Math.min(150, Motion.exit)
                easing.type: Motion.exitCurve
            }
            NumberAnimation {
                target: root
                property: "scale"
                from: 1
                to: 0.97
                duration: Math.min(150, Motion.exit)
                easing.type: Motion.exitCurve
            }
        }
    }

    contentItem: ColumnLayout {
        spacing: 12

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 28
            spacing: 12

            StyledText {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                text: root.agentSelection ? "CHOOSE AGENT" : "CHOOSE MODEL"
                font.pixelSize: Styling.fontSize(-3)
                font.weight: Font.Medium
                font.letterSpacing: 1.2
                color: Colors.outline
                elide: Text.ElideRight
            }

            Button {
                id: closeButton
                Layout.preferredWidth: 28
                Layout.preferredHeight: 28
                Layout.alignment: Qt.AlignVCenter
                padding: 0
                hoverEnabled: true
                activeFocusOnTab: true
                Accessible.name: root.agentSelection ? "Close agent selector" : "Close model selector"

                contentItem: StyledText {
                    text: "×"
                    color: closeButton.hovered || closeButton.visualFocus ? Colors.primary : Colors.outline
                    font.pixelSize: Styling.fontSize(1)
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: StyledRect {
                    variant: closeButton.hovered || closeButton.visualFocus ? "focus" : "transparent"
                    radius: Styling.radius(4)
                    border.width: closeButton.visualFocus ? Config.controlBorderWidth : 0
                    border.color: Colors.primary
                }

                StyledToolTip {
                    show: closeButton.hovered
                    tooltipText: "Close"
                }

                onClicked: root.close()
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 40
            spacing: 8

            SearchInput {
                id: searchInput
                Layout.fillWidth: true
                Layout.preferredHeight: 40
                placeholderText: root.agentSelection ? "Search agents…" : "Search models…"
                iconText: "⌕"
                variant: "common"
                radius: Styling.radius(4)
                border.width: Config.controlBorderWidth
                border.color: Qt.alpha(Colors.primary, searchInput.inputActiveFocus ? 0.7 : searchHover.hovered ? 0.35 : 0.18)

                HoverHandler {
                    id: searchHover
                }

                onSearchTextChanged: text => {
                    root.updateFilteredModels();
                }

                onDownPressed: {
                    if (root.filteredModels.length > 0) {
                        if (root.selectedIndex < root.filteredModels.length - 1) {
                            root.selectedIndex++;
                        } else if (root.selectedIndex === -1) {
                            root.selectedIndex = 0;
                        }
                        modelList.currentIndex = root.selectedIndex;
                    }
                }

                onUpPressed: {
                    if (root.selectedIndex > 0) {
                        root.selectedIndex--;
                        modelList.currentIndex = root.selectedIndex;
                    } else if (root.selectedIndex === -1 && root.filteredModels.length > 0) {
                        root.selectedIndex = root.filteredModels.length - 1;
                        modelList.currentIndex = root.selectedIndex;
                    }
                }

                onAccepted: {
                    if (root.filteredModels.length > 0 && root.selectedIndex >= 0) {
                        let m = root.filteredModels[root.selectedIndex];
                        root.selectModel(m);
                    }
                }

                onEscapePressed: {
                    root.close();
                }
            }

            // Refresh remains a two-step action so an accidental click cannot reload agents.
            Button {
                id: refreshBtn

                property bool confirming: false

                // Reset state when focus is lost
                onActiveFocusChanged: {
                    if (!activeFocus && confirming) {
                        confirming = false;
                    }
                }

                Layout.preferredWidth: confirming ? 96 : 40
                Layout.preferredHeight: 40

                Behavior on Layout.preferredWidth {
                    enabled: Config.animDuration > 0
                    NumberAnimation {
                        duration: Motion.feedback
                        easing.type: Motion.feedbackCurve
                    }
                }

                flat: true
                padding: 4
                hoverEnabled: true
                activeFocusOnTab: true
                Accessible.name: refreshBtn.confirming
                    ? (root.agentSelection ? "Confirm refresh agents" : "Confirm refresh models")
                    : (root.agentSelection ? "Refresh agents" : "Refresh models")

                contentItem: RowLayout {
                    spacing: 8

                    Item {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        Layout.alignment: Qt.AlignVCenter

                        Text {
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferFullHinting
                            id: refreshIcon
                            anchors.centerIn: parent
                            text: Ai.activeSession.fetchingModels ? Icons.circleNotch : (refreshBtn.confirming ? Icons.sync : Icons.arrowCounterClockwise)
                            font.family: Icons.font
                            font.pixelSize: 20
                            color: refreshBtn.confirming || refreshBtn.hovered || refreshBtn.visualFocus ? Colors.primary : Colors.outline

                            RotationAnimation on rotation {
                                loops: Animation.Infinite
                                from: 0
                                to: 360
                                duration: 1000
                                running: Ai.activeSession.fetchingModels && Config.animDuration > 0
                                onRunningChanged: {
                                    if (!running) {
                                        refreshIcon.rotation = 0;
                                    }
                                }
                            }
                        }
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        verticalAlignment: Text.AlignVCenter
                        text: "Refresh?"
                        font.pixelSize: Styling.fontSize(-2)
                        font.weight: Font.Medium
                        color: Colors.primary
                        elide: Text.ElideRight

                        opacity: refreshBtn.confirming ? 1 : 0
                        visible: opacity > 0

                        Behavior on opacity {
                            enabled: Config.animDuration > 0
                            NumberAnimation {
                                duration: Motion.feedback
                                easing.type: Motion.feedbackCurve
                            }
                        }
                    }
                }

                background: StyledRect {
                    variant: refreshBtn.confirming || refreshBtn.down ? "focus" : refreshBtn.hovered || refreshBtn.visualFocus ? "common" : "transparent"
                    radius: Styling.radius(4)
                    border.width: Config.controlBorderWidth
                    border.color: Qt.alpha(Colors.primary, refreshBtn.visualFocus ? 0.9 : refreshBtn.confirming ? 0.7 : refreshBtn.hovered ? 0.5 : 0.18)
                }

                onClicked: {
                    if (!confirming) {
                        confirming = true;
                    } else {
                        Ai.activeSession.fetchAvailableModels();
                        confirming = false;
                    }
                }

                Keys.onReturnPressed: clicked()
                Keys.onEnterPressed: clicked()
                Keys.onEscapePressed: event => {
                    event.accepted = true;
                    // Focus back to search (losing focus will auto-collapse confirming state)
                    searchInput.focusInput();
                }
            }
        }

        // ACP Agent List
        ListView {
            id: modelList
            Layout.fillWidth: true
            // Limit height to 5 items (5 * 48 = 240)
            Layout.preferredHeight: Math.min(contentHeight, 240)
            clip: true

            model: root.filteredModels

            property bool enableScrollAnimation: true

            Behavior on contentY {
                enabled: Config.animDuration > 0 && modelList.enableScrollAnimation && !modelList.moving
                NumberAnimation {
                    duration: Motion.feedback
                    easing.type: Motion.feedbackCurve
                }
            }

            // Handle smooth auto-scroll on index change
            onCurrentIndexChanged: {
                if (currentIndex >= 0) {
                    let itemY = currentIndex * 48;
                    let itemHeight = 48;
                    let viewportTop = contentY;
                    let viewportBottom = viewportTop + height;

                    if (itemY < viewportTop) {
                        // Item above viewport, scroll up
                        contentY = itemY;
                    } else if (itemY + itemHeight > viewportBottom) {
                        // Item below viewport, scroll down
                        contentY = itemY + itemHeight - height;
                    }
                }
            }

            ScrollBar.vertical: ScrollBar {
                id: modelScrollBar
                width: 8
                padding: 2
                active: true
                visible: modelList.contentHeight > modelList.height
                background: null
                contentItem: Rectangle {
                    implicitWidth: 4
                    implicitHeight: 48
                    radius: Math.min(Styling.radius(4), implicitWidth / 2)
                    color: Qt.alpha(Colors.primary, modelScrollBar.pressed ? 0.75 : modelScrollBar.hovered ? 0.5 : 0.28)
                }
            }

            delegate: Button {
                id: delegateBtn
                required property var modelData
                width: modelList.width
                height: 48
                flat: true
                padding: 6
                leftPadding: 10
                rightPadding: 10
                hoverEnabled: true
                opacity: enabled ? 1 : 0.45

                // Controlled by ListView's currentIndex via root.selectedIndex
                property bool isSelected: ListView.isCurrentItem
                property bool isActiveModel: root.selectingSessionModel
                    ? Ai.activeSession.currentSessionModelId === modelData.id
                    : Ai.activeSession.currentModel && Ai.activeSession.currentModel.id === modelData.id

                Accessible.name: modelData.name + (isActiveModel ? ", current model" : "")
                Accessible.description: root.selectingSessionModel ? (modelData.description || "") : "ACP " + modelData.command.join(" ")

                contentItem: RowLayout {
                    spacing: 10

                    StyledRect {
                        id: iconRect
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 32
                        Layout.alignment: Qt.AlignVCenter

                        variant: "common"
                        radius: Styling.radius(4)

                        property string finalIconSource: {
                            var src = "";
                            if (typeof modelData !== "undefined" && modelData !== null) {
                                // Check explicit icon first
                                if (modelData.icon && typeof modelData.icon === "string" && modelData.icon.indexOf(".svg") !== -1) {
                                    src = modelData.icon;
                                } else
                                // Fallback to provider icon
                                if (modelData.api_format) {
                                    src = root.getProviderIcon(modelData.api_format);
                                }
                            }
                            return src;
                        }

                        // SVG Icon (if available)
                        Image {
                            anchors.centerIn: parent
                            width: 18
                            height: 18
                            source: iconRect.finalIconSource
                            visible: iconRect.finalIconSource.length > 0
                            fillMode: Image.PreserveAspectFit
                            mipmap: true
                            asynchronous: true

                            layer.enabled: true
                            layer.effect: MultiEffect {
                                brightness: 1.0
                                contrast: 0.0
                                colorization: 1.0
                                colorizationColor: delegateBtn.isActiveModel ? Colors.primary : Colors.outline
                            }
                        }

                        // Font Icon (fallback)
                        Text {
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferFullHinting
                            anchors.centerIn: parent
                            text: {
                                if (iconRect.finalIconSource.length > 0)
                                    return "";
                                if (typeof modelData === "undefined" || modelData === null)
                                    return Icons.robot;

                                switch (modelData.icon) {
                                case "sparkles":
                                    return Icons.sparkle;
                                case "openai":
                                    return Icons.lightning;
                                case "wind":
                                    return Icons.sparkle;
                                default:
                                    return Icons.robot;
                                }
                            }
                            font.family: Icons.font
                            font.pixelSize: 18
                            visible: iconRect.finalIconSource.length === 0
                            color: delegateBtn.isActiveModel ? Colors.primary : Colors.outline
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignVCenter
                        spacing: 3

                        StyledText {
                            Layout.fillWidth: true
                            text: modelData.name
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: delegateBtn.isActiveModel ? Font.DemiBold : Font.Medium
                            color: Colors.overSurface
                            elide: Text.ElideRight
                        }

                        StyledText {
                            Layout.fillWidth: true
                            visible: text.length > 0
                            text: root.selectingSessionModel ? (modelData.description || "") : "ACP • " + modelData.command.join(" ")
                            font.pixelSize: Styling.fontSize(-3)
                            color: Colors.outline
                            elide: Text.ElideRight
                        }
                    }

                    StyledText {
                        Layout.preferredWidth: 16
                        Layout.alignment: Qt.AlignVCenter
                        text: delegateBtn.isActiveModel ? "✓" : ""
                        color: Colors.primary
                        font.pixelSize: Styling.fontSize(1)
                        horizontalAlignment: Text.AlignHCenter
                    }
                }

                background: StyledRect {
                    variant: delegateBtn.isActiveModel || delegateBtn.down ? "focus" : delegateBtn.isSelected || delegateBtn.hovered || delegateBtn.visualFocus ? "common" : "transparent"
                    radius: Styling.radius(4)
                    border.width: delegateBtn.isActiveModel || delegateBtn.isSelected || delegateBtn.visualFocus ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, delegateBtn.visualFocus ? 0.9 : delegateBtn.isSelected || delegateBtn.hovered ? 0.5 : 0.4)
                }

                onClicked: {
                    root.selectModel(modelData);
                }

                onHoveredChanged: {
                    if (hovered) {
                        root.selectedIndex = index;
                        modelList.currentIndex = index;
                    }
                }
            }
        }

        StyledText {
            Layout.fillWidth: true
            Layout.preferredHeight: 48
            visible: root.filteredModels.length === 0
            text: searchInput.text.length > 0 ? "No models match. Try another search."
                : root.agentSelection ? "No agents available." : "No models available."
            font.pixelSize: Styling.fontSize(-2)
            color: Colors.outline
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.WordWrap
        }
    }
}
