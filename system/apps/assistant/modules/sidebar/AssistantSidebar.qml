import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell.Widgets
import qs.modules.theme
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.globals
import Quickshell
import Quickshell.Io

Item {
    id: root
    anchors.fill: parent

    IpcHandler {
        target: "assistant-backend-" + root.targetScreen.name
        function openMenu(): string {
            backendButton.clicked();
            return menuStatus();
        }
        function menuStatus(): string {
            let choices = [];
            for (let i = 0; i < backendMenu.count; i++) choices.push(backendMenu.itemAt(i).text);
            return JSON.stringify({visible: backendMenu.visible, opened: backendMenu.opened,
                buttonVisible: backendButton.visible, choices: choices});
        }
        function selectBackend(agentId: string): string {
            for (let i = 0; i < backendMenu.count; i++) {
                let choice = backendMenu.itemAt(i);
                if (choice.agentId === agentId) { choice.triggered(); return agentId; }
                // The combined "Planner + OpenCode" entry also answers for "codex-opencode".
                if (choice.agentIds && choice.agentIds.indexOf(agentId) >= 0) {
                    if (Ai.activeSession.currentAgentId !== agentId) Ai.newSession(agentId);
                    return agentId;
                }
            }
            return "Unknown backend";
        }
        function closeMenu(): void { backendMenu.close(); }

    }

    readonly property var dweeboPrompts: [
        "Spill your circuits to Dweebo...",
        "What’s the mission, human?",
        "Tell Dweebo what’s on your mind...",
        "Psst... got a question for me?",
        "Drop a thought in my robo-brain...",
        "Ask away, organic lifeform...",
        "What are we figuring out today?",
        "Beep boop—your turn to talk...",
        "Give Dweebo the short version...",
        "I’m listening. Probably...",
        "Send a thought into the void (me)...",
        "Need a hand, or just a robot?"
    ]
    property string randomDweeboPrompt: ""

    function chooseRandomDweeboPrompt() {
        if (dweeboPrompts.length < 2)
            return;
        let nextPrompt = randomDweeboPrompt;
        while (nextPrompt === randomDweeboPrompt)
            nextPrompt = dweeboPrompts[Math.floor(Math.random() * dweeboPrompts.length)];
        randomDweeboPrompt = nextPrompt;
    }

    required property ShellScreen targetScreen
    property bool tiled: false
    property bool windowFocused: true

    onTiledChanged: {
        if (root.active) {
            root.wantsFocus = true;
            Qt.callLater(root.focusSearchInput);
        }
    }

    readonly property bool active: GlobalStates.assistantAvailable
        && GlobalStates.assistantVisible
        && targetScreen.name === GlobalStates.assistantScreenName
    // Map directly at the final position: opening and closing must not wait
    // for animation frames while a busy conversation updates the UI thread.
    readonly property bool presented: active
    readonly property Item blurTarget: sidebarBackground
    property alias hitbox: sidebarContainer
    property alias resizeHitbox: resizeHandle
    readonly property bool hasActiveFocus: currentPage?.input.activeFocus ?? false
    property Item currentPage: null

    property var splitSessions: []
    readonly property var visibleSessions: Ai.sessions.filter(s => s === Ai.activeSession || root.splitSessions.includes(s))

    function toggleSplit(session) {
        if (session === Ai.activeSession) return;
        const index = root.splitSessions.indexOf(session);
        let next = root.splitSessions.slice();
        if (index >= 0) next.splice(index, 1);
        else next.push(session);
        root.splitSessions = next;
    }

    Connections {
        target: Ai
        function onSessionsReadyChanged() { if (root.active) Ai.ensureSession(); }
        function onSessionsChanged() { root.splitSessions = root.splitSessions.filter(s => Ai.sessions.includes(s)); }
    }

    readonly property int sidebarMargin: 4
    property bool wantsFocus: false
    property int canopyVariation: Math.floor(Math.random() * 6)
    property bool menuExpanded: false
    property real menuWidth: 250
    property list<var> slashCommands: [
        {
            name: "agent",
            description: "Switch ACP agent"
        },
        {
            name: "model",
            description: "Switch the active agent model"
        },
        {
            name: "help",
            description: "Show help"
        },
        {
            name: "new",
            description: "Start a new ACP session"
        },
        {
            name: "usage",
            description: "Check plan quota and reset times"
        },
        {
            name: "terminal",
            description: "Open terminal in working directory"
        },
        {
            name: "status",
            description: "Show ACP connection status"
        }
    ]

    readonly property real maximumSidebarWidth: Math.max(0, root.width - root.sidebarMargin - resizeHandle.width)
    readonly property real minimumSidebarWidth: Math.min(300, maximumSidebarWidth)

    function resizeSidebar(requestedWidth) {
        GlobalStates.assistantWidth = Math.round(Math.max(minimumSidebarWidth,
            Math.min(maximumSidebarWidth, requestedWidth)));
    }

    function saveSidebarWidth() {
        Config.ai.sidebarWidth = GlobalStates.assistantWidth;
    }

    onWidthChanged: {
        if (!root.tiled && root.width > 0)
            resizeSidebar(GlobalStates.assistantWidth);
    }

    function requestKeyboardFocus() {
        if (root.active) root.wantsFocus = true;
    }

    // Follow the visible tab order and wrap at either end.
    function switchSessionTab(direction) {
        const sessions = Ai.sessions;
        if (sessions.length < 2) return;
        const index = sessions.indexOf(Ai.activeSession);
        const next = (index + direction + sessions.length) % sessions.length;
        Ai.selectSession(sessions[next]);
        Qt.callLater(root.focusSearchInput);
    }

    Shortcut {
        sequence: "Ctrl+H"
        context: Qt.WindowShortcut
        enabled: root.active && root.windowFocused && Ai.sessions.length > 1
        onActivated: root.switchSessionTab(-1)
    }

    Shortcut {
        sequence: "Ctrl+L"
        context: Qt.WindowShortcut
        enabled: root.active && root.windowFocused && Ai.sessions.length > 1
        onActivated: root.switchSessionTab(1)
    }

    Shortcut {
        sequence: "Ctrl+\\"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.active && root.windowFocused && Ai.sessions.length > 1
        onActivated: {
            const sessions = Ai.sessions;
            const index = sessions.indexOf(Ai.activeSession);
            const next = (index + 1) % sessions.length;
            root.toggleSplit(sessions[next]);
        }
    }

    Shortcut {
        sequence: "Ctrl+Q"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.active && root.windowFocused && Ai.sessions.length > 0
        onActivated: {
            Ai.closeSession(Ai.activeSession);
            if (Ai.sessions.length > 0) Qt.callLater(root.focusSearchInput);
        }
    }

    Shortcut {
        sequence: "Ctrl+T"
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.active && root.windowFocused
        onActivated: {
            Ai.newSession();
            root.menuExpanded = false;
            Qt.callLater(root.focusSearchInput);
        }
    }

    function focusSearchInput() {
        currentPage?.input.forceActiveFocus();
    }

    function approvePendingCommand() {
        const session = Ai.activeSession;
        if (!session) return false;
        for (let i = 0; i < session.currentChat.length; i++) {
            const message = session.currentChat[i];
            if (message.functionPending === true
                    && session.pendingPermissions[String(message.permissionRequestId)]) {
                session.approveCommand(i);
                return true;
            }
        }
        return false;
    }

    // Window-scoped so approval works from the composer or a focused button.
    Shortcut {
        sequences: ["Return", "Enter"]
        context: Qt.WindowShortcut
        autoRepeat: false
        enabled: root.active && root.windowFocused
            && !!Ai.activeSession
            && Object.keys(Ai.activeSession.pendingPermissions).length > 0
        onActivated: root.approvePendingCommand()
    }

    function sendCurrentMessage() {
        const mainChatArea = currentPage;
        if (!mainChatArea) return;
        const inputField = mainChatArea.input;
        const chatView = mainChatArea.chat;
        if (Ai.activeSession.waitingForCodexSignIn || Ai.activeSession.isBusy || Ai.activeSession.switchingSessionModel || (!inputField.text.trim() && mainChatArea.pendingAttachments.length === 0))
            return;
        // Keep typing available while the pointer remains over this window.
        root.wantsFocus = root.tiled || panelHover.hovered;
        if (!root.wantsFocus) inputField.focus = false;
        chatView.followBottom = true;
        Ai.activeSession.sendMessage(inputField.text.trim(), mainChatArea.pendingAttachments.length > 0 ? mainChatArea.pendingAttachments : undefined);
        inputField.text = "";
        mainChatArea.clearAttachments();
    }

    Connections {
        target: GlobalStates
        function onAssistantFocusRequested(wasAlreadyOpen) {
            if (targetScreen.name === GlobalStates.assistantScreenName) {
                Qt.callLater(() => {
                    if (!root.active) return;
                    root.wantsFocus = true;
                    focusSearchInput();
                });
            }
        }
    }

    onActiveChanged: {
        if (active) {
            canopyVariation = (canopyVariation + 1 + Math.floor(Math.random() * 5)) % 6;
            Ai.ensureSession();
            Ai.activeSession.refreshPlanUsage(false);
            root.wantsFocus = true;
            Qt.callLater(() => {
                focusSearchInput();
            });
        } else {
            root.wantsFocus = false;
        }
    }

    Timer {
        interval: 60000
        repeat: true
        running: root.active
        onTriggered: Ai.activeSession.refreshPlanUsage(false)
    }

    MouseArea {
        anchors.fill: parent
        propagateComposedEvents: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: mouse => {
            if (!root.wantsFocus)
                root.wantsFocus = true;
            mouse.accepted = false;
        }
    }

    MouseArea {
        id: resizeHandle
        width: 16
        height: sidebarContainer.height
        y: sidebarContainer.y
        visible: !root.tiled && sidebarContainer.visible && root.active
        cursorShape: Qt.SplitHCursor
        preventStealing: true
        z: 10

        x: {
            if (root.tiled) return 0;
            if (GlobalStates.assistantPosition === "left")
                return sidebarContainer.x + sidebarContainer.width;
            return sidebarContainer.x - width;
        }

        property real pressMouseX: 0
        property int pressWidth: 0
        property real pendingWidth: 0

        function finishResize() {
            resizeFrame.stop();
            root.resizeSidebar(pendingWidth);
            root.saveSidebarWidth();
        }

        Timer {
            id: resizeFrame
            interval: 16
            onTriggered: root.resizeSidebar(resizeHandle.pendingWidth)
        }

        StyledRect {
            width: 3
            height: 48
            anchors.centerIn: parent
            variant: "primary"
            radius: Styling.radius(4)
            opacity: resizeHandle.containsMouse || resizeHandle.pressed ? 1 : 0.5
        }
        hoverEnabled: true

        onPressed: {
            resizeAnimation.stop();
            resizeFrame.stop();
            let mapped = mapToItem(root, mouseX, 0);
            pressMouseX = mapped.x;
            pressWidth = GlobalStates.assistantWidth;
            pendingWidth = pressWidth;
        }

        onPositionChanged: mouse => {
            if (!pressed)
                return;
            let mapped = mapToItem(root, mouse.x, mouse.y);
            let delta;
            if (GlobalStates.assistantPosition === "right")
                delta = pressMouseX - mapped.x;
            else
                delta = mapped.x - pressMouseX;
            pendingWidth = pressWidth + delta;
            if (!resizeFrame.running)
                resizeFrame.start();
        }

        onReleased: finishResize()
        onCanceled: finishResize()
        onDoubleClicked: {
            root.resizeSidebar(400);
            root.saveSidebarWidth();
        }
        StyledToolTip {
            show: parent.containsMouse && !parent.pressed
            tooltipText: "Drag to resize · double-click to reset"
        }
    }

    Item {
        id: sidebarContainer
        width: root.tiled ? parent.width : GlobalStates.assistantWidth + root.sidebarMargin
        Behavior on width {
            enabled: !root.tiled && !resizeHandle.pressed && Motion.enabled
            NumberAnimation {
                id: resizeAnimation
                duration: Motion.resize
                easing.type: Easing.OutCubic
            }
        }
        height: parent.height

        // Pointer entry must acquire the layer's keyboard seat, not merely
        // leave a locally focused editor with a blinking but inert caret.
        HoverHandler {
            id: panelHover
            onHoveredChanged: {
                if (!root.active || root.tiled) return;
                root.wantsFocus = hovered;
                if (hovered) {
                    const editor = root.Window.window?.activeFocusItem;
                    if (!editor || typeof editor.cursorPosition !== "number")
                        root.focusSearchInput();
                }
            }
        }
        TapHandler {
            onPressedChanged: { if (pressed) root.requestKeyboardFocus(); }
        }

        x: {
            if (root.tiled) return 0;
            if (GlobalStates.assistantPosition === "left")
                return 0;
            return parent.width - width;
        }
        visible: root.presented

        StyledRect {
            id: sidebarBackground
            barSurface: Styling.shellStyle !== "guilloche"
            canopyVariation: root.canopyVariation
            anchors.fill: parent
            anchors.topMargin: root.tiled ? 0 : root.sidebarMargin
            anchors.bottomMargin: root.tiled ? 0 : root.sidebarMargin
            anchors.leftMargin: !root.tiled && GlobalStates.assistantPosition === "left" ? root.sidebarMargin : 0
            anchors.rightMargin: !root.tiled && GlobalStates.assistantPosition === "right" ? root.sidebarMargin : 0
            variant: "bg"
            radius: Config.roundness

            ColumnLayout {
                anchors.fill: parent
                anchors.topMargin: 8
                anchors.bottomMargin: 8
                spacing: 0

                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 56

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 12
                        anchors.rightMargin: 12
                        spacing: 4

                        Button {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 36
                            flat: true
                            padding: 0
                            contentItem: StyledText {
                                text: Icons.list
                                font.family: Icons.font
                                font.pixelSize: Styling.fontSize(2)
                                color: root.menuExpanded ? Styling.srItem("overprimary") : Colors.overSurface
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: StyledRect {
                                variant: root.menuExpanded ? "primary" : parent.hovered || parent.visualFocus ? "focus" : "common"
                                radius: Styling.radius(8)
                                opacity: root.menuExpanded || parent.hovered || parent.visualFocus ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Config.animDuration / 4
                                    }
                                }
                            }
                            onClicked: root.menuExpanded = !root.menuExpanded
                        }

                        Button {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 36
                            flat: true
                            padding: 0
                            contentItem: StyledText {
                                text: Icons.edit
                                font.family: Icons.font
                                font.pixelSize: Styling.fontSize(2)
                                color: Colors.overSurface
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: StyledRect {
                                variant: parent.hovered || parent.visualFocus ? "focus" : "common"
                                radius: Styling.radius(8)
                                opacity: parent.hovered || parent.visualFocus ? 1 : 0
                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Config.animDuration / 4
                                    }
                                }
                            }
                            StyledToolTip {
                                show: parent.hovered
                                tooltipText: "New chat — other chats keep working"
                            }
                            onClicked: {
                                Ai.newSession();
                                root.menuExpanded = false;
                            }
                        }

                        Button {
                            id: backendButton
                            objectName: "assistantBackendButton"
                            Layout.preferredWidth: 88
                            Layout.preferredHeight: 36
                            flat: true
                            padding: 4
                            onClicked: {
                                backendMenu.open();
                            }
                            contentItem: StyledText {
                                text: "Backend"
                                color: Colors.overSurface
                                font.pixelSize: Styling.fontSize(-2)
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: StyledRect {
                                variant: parent.hovered || parent.visualFocus ? "focus" : "common"
                                radius: Styling.radius(8)
                                border.color: Qt.alpha(Colors.primary, parent.hovered || parent.visualFocus ? 0.40 : 0.14)
                                border.width: Config.controlBorderWidth
                            }
                        }

                        Button {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 36
                            flat: true
                            padding: 0

                            contentItem: StyledText {
                                text: Icons.pin
                                font.family: Icons.font
                                font.pixelSize: Styling.fontSize(2)
                                color: GlobalStates.assistantPinned ? Colors.primary : Colors.overSurface
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: StyledRect {
                                variant: parent.hovered || parent.visualFocus ? "focus" : "common"
                                fillColor: GlobalStates.assistantPinned
                                    ? Qt.alpha(Colors.primary, parent.hovered || parent.visualFocus ? 0.22 : 0.12)
                                    : "transparent"
                                enableBorder: false
                                radius: Styling.radius(8)
                                opacity: GlobalStates.assistantPinned || parent.hovered || parent.visualFocus ? 1 : 0

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Config.animDuration / 4
                                    }
                                }
                            }

                            objectName: "assistantPinButton"
                            StyledToolTip {
                                show: parent.hovered
                                tooltipText: root.tiled ? "Return to sidebar" : "Tile assistant window"
                            }
                            onClicked: {
                                GlobalStates.assistantPinned = !GlobalStates.assistantPinned;
                                Config.ai.sidebarPinnedOnStartup = GlobalStates.assistantPinned;
                            }
                        }

                        StyledText {
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            text: "Dweebo"
                            font.family: Styling.orbitalFamily ? Styling.displayFont : Config.theme.font
                            font.pixelSize: Styling.fontSize(0)
                            font.weight: Font.DemiBold
                            color: Colors.overSurface
                            elide: Text.ElideRight
                        }

                        StyledRect {
                            objectName: "assistantStatusBubble"
                            id: statusBubble
                            readonly property int markerSpace: Styling.orbitalFamily ? 10 : 0
                            Layout.preferredWidth: statusLabel.implicitWidth + markerSpace + 16
                            Layout.maximumWidth: Math.max(48, root.hitbox.width - 260)
                            Layout.preferredHeight: 24
                            variant: "common"
                            radius: Config.roundness

                            backgroundOpacity: Styling.orbitalFamily ? 0 : -1
                            Rectangle {
                                visible: statusBubble.markerSpace > 0
                                anchors.left: parent.left
                                anchors.leftMargin: 8
                                anchors.verticalCenter: parent.verticalCenter
                                width: 6
                                height: width
                                radius: width / 2
                                color: statusLabel.color
                            }
                            StyledText {
                                id: statusLabel
                                objectName: "assistantStatusLabel"
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left
                                anchors.leftMargin: 8 + statusBubble.markerSpace
                                anchors.right: parent.right
                                anchors.rightMargin: 8
                                elide: Text.ElideRight
                                horizontalAlignment: Text.AlignHCenter
                                text: Ai.activeSession.activityStatus
                                font.pixelSize: Styling.fontSize(-2)
                                color: text === "Negative" || text === "Hung" ? Colors.error
                                    : text === "Positive" ? Colors.success
                                    : text === "Running" || text === "Waiting" ? Colors.primary : Colors.outline
                            }
                            MouseArea {
                                id: statusMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    Ai.activeSession.sessionEnabled = !Ai.activeSession.sessionEnabled;
                                }
                            }
                            StyledToolTip {
                                show: statusMouse.containsMouse
                                tooltipText: Ai.activeSession.activityStatus === "Waiting"
                                    ? "Waiting for your interaction" : Ai.activeSession.outcomeFinding || Ai.activeSession.statusText || statusLabel.text
                                description: Ai.activeSession.sessionEnabled
                                    ? "Click to turn the assistant off" : "Click to turn the assistant on"
                            }
                        }

                        Repeater {
                            model: [-1, 1]
                            delegate: Button {
                                required property int modelData
                                visible: !root.tiled
                                Layout.preferredWidth: 28
                                Layout.preferredHeight: 36
                                flat: true
                                padding: 0
                                enabled: modelData < 0
                                    ? GlobalStates.assistantWidth > root.minimumSidebarWidth
                                    : GlobalStates.assistantWidth < root.maximumSidebarWidth
                                contentItem: StyledText {
                                    text: parent.modelData < 0 ? "−" : "+"
                                    font.pixelSize: Styling.fontSize(3)
                                    color: Colors.primary
                                    opacity: parent.enabled ? 1 : 0.35
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: StyledRect {
                                    variant: parent.hovered ? "focus" : "transparent"
                                    radius: Math.max(0, Config.roundness)
                                }
                                StyledToolTip {
                                    show: parent.hovered
                                    tooltipText: modelData < 0 ? "Narrower panel" : "Wider panel"
                                }
                                onClicked: {
                                    root.resizeSidebar(GlobalStates.assistantWidth + modelData * 80);
                                    root.saveSidebarWidth();
                                }
                            }
                        }

                        Button {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 36
                            flat: true
                            padding: 0

                            contentItem: StyledText {
                                text: GlobalStates.assistantPosition === "right" ? Icons.caretRight : Icons.caretLeft
                                font.family: Icons.font
                                font.pixelSize: Styling.fontSize(2)
                                color: Colors.overSurface
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }

                            background: StyledRect {
                                variant: parent.hovered || parent.visualFocus ? "focus" : "common"
                                radius: Styling.radius(8)
                                opacity: parent.hovered || parent.visualFocus ? 1 : 0

                                Behavior on opacity {
                                    NumberAnimation {
                                        duration: Config.animDuration / 4
                                    }
                                }
                            }

                            onClicked: GlobalStates.hideAssistant()
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        width: parent.width
                        height: 1
                        color: Colors.outline
                        opacity: 0.15
                    }
                }

                Repeater {
                    model: Ai.sessionModel
                    delegate: Button {
                        id: attentionNotice
                        required property AiSession sessionObject
                        readonly property int questionCount: sessionObject.questionRequests.length
                        readonly property int approvalCount: Object.keys(sessionObject.pendingPermissions).length
                        objectName: "assistantAttention_" + sessionObject.channelId
                        Layout.fillWidth: true
                        Layout.topMargin: 8
                        Layout.leftMargin: 12
                        Layout.rightMargin: 12
                        visible: questionCount + approvalCount > 0
                        implicitHeight: visible ? noticeText.implicitHeight + 20 : 0
                        padding: 10
                        contentItem: StyledText {
                            id: noticeText
                            text: attentionNotice.sessionObject.sessionTitle + ": "
                                + (attentionNotice.questionCount ? "Question needs your answer" : "Approval needed")
                                + (attentionNotice.questionCount && attentionNotice.approvalCount ? " · Approval needed" : "")
                                + " — Open tab"
                            wrapMode: Text.Wrap
                            color: Colors.primary
                        }
                        background: StyledRect {
                            variant: attentionNotice.hovered ? "focus" : "common"
                            radius: Styling.radius(4)
                        }
                        onClicked: {
                            Ai.selectSession(sessionObject);
                            GlobalStates.assistantFocusRequested(true);
                        }
                    }
                }

                Flow {
                    id: sessionStrip
                    objectName: "assistantSessionTabs"
                    Layout.fillWidth: true
                    Layout.topMargin: 8
                    Layout.preferredHeight: visible ? implicitHeight : 0
                    spacing: 12
                    readonly property int columns: Math.max(1, Math.min(sessionRepeater.count,
                        Math.floor((width + spacing) / (180 + spacing))))
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    visible: Ai.sessions.length > 0
                    Repeater {
                        id: sessionRepeater
                        model: Ai.sessionModel
                        delegate: Button {
                            id: sessionTab
                            objectName: "assistantSessionTab_" + sessionObject.channelId
                            required property AiSession sessionObject
                            required property int index
                            readonly property int rowCount: Math.min(sessionStrip.columns,
                                sessionRepeater.count - Math.floor(index / sessionStrip.columns) * sessionStrip.columns)
                            readonly property AiSession modelData: sessionObject
                            readonly property bool selected: Ai.activeSession === modelData
                            readonly property bool split: !selected && root.splitSessions.includes(modelData)
                            readonly property bool needsAnswer: modelData.questionRequests.length > 0
                                || Object.keys(modelData.pendingPermissions).length > 0
                            readonly property string activityStatus: modelData.activityStatus
                            readonly property string statusSymbol: {
                                switch (activityStatus) {
                                case "Running": case "Connecting": return Icons.dotsThree;
                                case "Positive": return Icons.check;
                                case "Waiting": return Icons.help;
                                case "Negative": case "Hung": return Icons.alert;
                                case "Stopped": return Icons.stop;
                                case "Ready": return Icons.circle;
                                default: return Icons.minus;
                                }
                            }
                            readonly property string statusDescription: activityStatus === "Positive" ? "Finished"
                                : activityStatus === "Negative" ? "Error"
                                : activityStatus === "Waiting" ? "Waiting for "
                                    + (modelData.questionRequests.length > 0 ? "your answer" : "approval")
                                    + (modelData.questionRequests.length > 0 && Object.keys(modelData.pendingPermissions).length > 0 ? " and approval" : "")
                                : activityStatus
                            readonly property bool closable: true
                            width: (sessionStrip.width - sessionStrip.spacing * (rowCount - 1)) / rowCount
                            height: 32
                            flat: true
                            padding: 0
                            leftPadding: 12
                            rightPadding: closable ? 30 : 12
                            onClicked: Ai.selectSession(modelData)
                            // Button.clicked has no modifier data; route pointer clicks through MouseArea.
                            MouseArea {
                                anchors.fill: parent
                                acceptedButtons: Qt.LeftButton
                                onPressed: sessionTab.forceActiveFocus()
                                onClicked: mouse => {
                                    if (mouse.modifiers & Qt.ShiftModifier)
                                        root.toggleSplit(sessionTab.modelData);
                                    else
                                        Ai.selectSession(sessionTab.modelData);
                                }
                            }
                            background: StyledRect {
                                variant: sessionTab.needsAnswer ? "primary" : sessionTab.selected || sessionTab.hovered || sessionTab.split ? "focus" : "internalbg"
                                // Leave room for the outline where the corner arcs meet.
                                radius: Math.min(Styling.radius(0), sessionTab.height / 2 - 1)
                                fillColor: sessionTab.needsAnswer ? Colors.primary : "transparent"
                                backgroundOpacity: sessionTab.needsAnswer ? 1 : -1
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: sessionTab.split
                                color: "transparent"
                                border.width: 1
                                border.color: Qt.alpha(Colors.primary, 0.65)
                                radius: Math.min(Styling.radius(0), sessionTab.height / 2 - 1)
                                enabled: false
                                z: 2
                            }
                            contentItem: RowLayout {
                                spacing: 7
                                StyledText {
                                    Layout.preferredWidth: 14
                                    objectName: "assistantSessionTabStatus"
                                    text: sessionTab.statusSymbol
                                    color: sessionTab.needsAnswer ? Colors.overPrimary : sessionTab.selected && Styling.shellStyle !== "orbit-dither" ? Colors.primary : Colors.overSurface
                                    font.family: Icons.font
                                    font.pixelSize: 12
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                StyledText {
                                    id: tabTitle
                                    Layout.fillWidth: true
                                    text: {
                                        const title = sessionTab.modelData.sessionTitle.replace(/\s+/g, " ").trim();
                                        const shortTitle = title.split(" ").slice(0, 5).join(" ").slice(0, 32).trim();
                                        return shortTitle + (shortTitle.length < title.length ? "…" : "");
                                    }
                                    color: sessionTab.needsAnswer ? Colors.overPrimary : sessionTab.selected && Styling.shellStyle !== "orbit-dither" ? Colors.primary : Colors.overSurface
                                    opacity: sessionTab.needsAnswer || sessionTab.selected ? 1 : 0.75
                                    font.family: Config.theme.font
                                    font.pixelSize: Styling.fontSize(-2)
                                    font.weight: sessionTab.selected ? Font.Medium : Font.Normal
                                    renderType: Text.NativeRendering
                                    elide: Text.ElideRight
                                    verticalAlignment: Text.AlignVCenter
                                }
                            }
                            StyledToolTip {
                                show: sessionTab.hovered && !closeTab.hovered
                                tooltipText: sessionTab.modelData.sessionTitle
                                description: sessionTab.statusDescription + " · Shift+click to show side by side"
                            }
                            Button {
                                id: closeTab
                                objectName: "assistantSessionTabClose"
                                anchors.right: parent.right
                                anchors.rightMargin: 4
                                anchors.verticalCenter: parent.verticalCenter
                                width: 24
                                height: 24
                                visible: sessionTab.closable
                                flat: true
                                padding: 0
                                opacity: sessionTab.needsAnswer || hovered || sessionTab.selected || sessionTab.hovered ? 1 : 0.4
                                onClicked: Ai.closeSession(sessionTab.modelData)
                                contentItem: StyledText {
                                    text: "×"
                                    color: sessionTab.needsAnswer ? Colors.overPrimary : Colors.overSurface
                                    font.pixelSize: Styling.fontSize(1)
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                }
                                background: StyledRect {
                                    variant: "focus"
                                    radius: Styling.radius(-4)
                                    opacity: closeTab.hovered ? 0.65 : 0
                                }
                                StyledToolTip {
                                    show: closeTab.hovered
                                    tooltipText: "Close chat"
                                    description: "Stops this chat's work"
                                }
                            }
                        }
                    }
                }

                GridLayout {
                    id: assistantSelectors
                    objectName: "assistantSelectors"
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.topMargin: 6
                    columns: width >= 640 && !presetPicker.expanded && !modelPicker.expanded && !sessionOptions.expanded ? 2 : 1
                    columnSpacing: 6
                    rowSpacing: 4
                    visible: root.active
                    AssistantPresetPicker {
                        id: presetPicker
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        visible: Ai.activeSession.isCodex
                    }
                    AssistantSessionOptions {
                        id: sessionOptions
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 1
                        Layout.alignment: Qt.AlignTop
                        visible: Ai.activeSession.autoModelSupported || Ai.activeSession.isPlannerOpenCode
                    }
                    AssistantModelPicker {
                        id: modelPicker
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredWidth: 1
                        Layout.columnSpan: presetPicker.visible || sessionOptions.visible ? 1 : assistantSelectors.columns
                        Layout.alignment: Qt.AlignTop
                    }
                    RowLayout {
                        objectName: "assistantBackendTabs"
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.columnSpan: assistantSelectors.columns
                        Layout.alignment: Qt.AlignTop
                        spacing: 6
                        visible: Ai.activeSession.usesOpenCodeModes

                        Button {
                            id: claudeTab
                            objectName: "assistantClaudeTab"
                            readonly property var session: Ai.activeSession
                            readonly property bool selected: session.activityTab === 0
                            readonly property bool running: session.isBusy
                            visible: session.isPlannerOpenCode
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 1
                            implicitHeight: 30
                            leftPadding: 10
                            rightPadding: 10
                            Accessible.name: session.plannerName + ", " + (running ? "working" : "idle")
                            background: StyledRect {
                                variant: claudeTab.selected || claudeTab.hovered || claudeTab.visualFocus ? "focus" : "internalbg"
                                radius: Styling.radius(8)
                                border.width: Config.controlBorderWidth
                                border.color: Qt.alpha(Colors.primary, claudeTab.running || claudeTab.selected ? 0.55 : 0.22)
                            }
                            contentItem: RowLayout {
                                spacing: 6
                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitWidth: 7
                                    implicitHeight: 7
                                    radius: 3.5
                                    color: claudeTab.running ? Colors.primary : Colors.outline
                                    opacity: claudeTab.running ? 1 : 0.6
                                    SequentialAnimation on opacity {
                                        running: claudeTab.running
                                        loops: Animation.Infinite
                                        NumberAnimation { to: 0.35; duration: 700 }
                                        NumberAnimation { to: 1; duration: 700 }
                                    }
                                }
                                StyledText {
                                    text: claudeTab.session.plannerName
                                    color: claudeTab.selected ? Colors.primary : Colors.overSurface
                                    font.pixelSize: Styling.fontSize(-2)
                                    font.weight: Font.DemiBold
                                }
                                StyledText {
                                    Layout.fillWidth: true
                                    text: claudeTab.session.currentModel ? claudeTab.session.currentModel.name : "Planner"
                                    color: Colors.outline
                                    font.pixelSize: Styling.fontSize(-3)
                                    elide: Text.ElideRight
                                }
                                StyledText {
                                    text: claudeTab.running ? "Working" : "Idle"
                                    color: claudeTab.running ? Colors.primary : Colors.outline
                                    font.pixelSize: Styling.fontSize(-3)
                                }
                            }
                            onClicked: session.activityTab = 0
                            StyledToolTip {
                                show: claudeTab.hovered
                                tooltipText: claudeTab.session.plannerName + ": planner and reviewer"
                                description: "Shows the chat. " + claudeTab.session.plannerName + " plans, picks the OpenCode mode for each task and reviews the result."
                            }
                        }
                        AssistantOpenCodeMode {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 0
                            Layout.preferredWidth: 1
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    Layout.topMargin: 4
                    Layout.bottomMargin: 6
                    spacing: 6

                    Button {
                        id: planUsageButton
                        Layout.fillWidth: true
                        Layout.minimumWidth: 0
                        Layout.preferredHeight: 30
                        flat: true
                        padding: 8
                        background: StyledRect {
                            variant: planUsageButton.hovered || planUsageButton.visualFocus ? "focus" : "internalbg"
                            radius: Styling.radius(8)
                        }
                        contentItem: StyledText {
                            text: Ai.activeSession.geminiPlanUsage ? Ai.activeSession.geminiStatusSummary : Ai.activeSession.checkingPlanUsage ? "Checking plan usage…" : Ai.activeSession.planUsageSummary
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-2)
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                        }
                        StyledToolTip {
                            show: planUsageButton.hovered
                            tooltipText: Ai.activeSession.geminiPlanUsage ? Ai.activeSession.geminiStatusDetails : Ai.activeSession.planUsageDetails || "Click for usage details"
                        }
                        onClicked: Ai.activeSession.refreshPlanUsage(true)
                    }

                    DeepSeekBalanceButton {
                        Layout.preferredHeight: 34
                        visible: Ai.activeSession.currentAgentId === "deepseek"
                    }

                    Button {
                        id: accountButton
                        objectName: "assistantAccountButton"
                        Layout.preferredHeight: 34
                        leftPadding: 10
                        rightPadding: 10
                        visible: Ai.activeSession.currentAgentId === "codex" || Ai.codexSignInActive
                        text: Ai.codexSignInActive ? "Sign-in in progress" : "Account"
                        contentItem: RowLayout {
                            spacing: 7
                            StyledText {
                                text: accountButton.text
                                color: Ai.codexSignInActive ? Colors.primary : Colors.overSurface
                                font.pixelSize: Styling.fontSize(-2)
                                font.weight: Font.DemiBold
                            }
                            StyledText {
                                text: accountMenu.opened ? Icons.caretUp : Icons.caretDown
                                color: Colors.primary
                                font.family: Icons.font
                                font.pixelSize: Styling.fontSize(-2)
                            }
                        }
                        background: StyledRect {
                            variant: accountButton.hovered || accountButton.visualFocus || accountMenu.opened ? "focus" : "internalbg"
                            radius: Styling.radius(8)
                            border.width: Config.controlBorderWidth
                            border.color: Qt.alpha(Colors.primary, Ai.codexSignInActive ? 0.65 : 0.22)
                        }
                        onClicked: accountMenu.open()
                        StyledToolTip {
                            show: accountButton.hovered && !accountMenu.opened
                            tooltipText: Ai.codexSignInActive ? "Finish sign-in in your browser" : "Manage the login shared by your Codex chats"
                        }

                        Menu {
                            id: accountMenu
                            width: Math.min(296, sidebarContainer.width - 24)
                            x: accountButton.width - width
                            y: accountButton.height + 6
                            padding: 6
                            background: StyledRect {
                                variant: "popup"
                                radius: Styling.radius(8)
                                border.width: 1
                                border.color: Qt.alpha(Colors.primary, 0.25)
                            }

                            component AccountAction: MenuItem {
                                id: action
                                required property string detail
                                height: visible ? implicitHeight : 0
                                implicitHeight: actionLabels.implicitHeight + topPadding + bottomPadding
                                padding: 10
                                Accessible.description: detail
                                background: StyledRect {
                                    variant: action.highlighted ? "focus" : "transparent"
                                    radius: Styling.radius(4)
                                }
                                contentItem: ColumnLayout {
                                    id: actionLabels
                                    spacing: 3
                                    opacity: action.enabled ? 1 : 0.65
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: action.text
                                        color: Colors.overSurface
                                        font.pixelSize: Styling.fontSize(-1)
                                        font.weight: Font.DemiBold
                                        wrapMode: Text.WordWrap
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        text: action.detail
                                        color: Colors.outline
                                        font.pixelSize: Styling.fontSize(-2)
                                        wrapMode: Text.WordWrap
                                    }
                                }
                            }

                            AccountAction {
                                text: "Switch Codex account…"
                                detail: enabled ? "Sign in with ChatGPT in your browser" : "Available when Codex chats are idle"
                                visible: !Ai.codexSignInActive
                                enabled: Ai.canChangeCodexAccount
                                onTriggered: Ai.switchCodexAccount()
                            }
                            AccountAction {
                                text: "Reload Codex login"
                                detail: "Use the login from your Codex CLI"
                                visible: !Ai.codexSignInActive
                                enabled: Ai.canChangeCodexAccount
                                onTriggered: Ai.reloadCodexAccount()
                            }
                            AccountAction {
                                text: "Cancel sign-in"
                                detail: "Finish signing in from your browser or cancel here"
                                visible: Ai.codexSignInActive
                                onTriggered: Ai.cancelCodexSignIn()
                            }
                        }
                    }
                }

                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: root.visibleSessions.length > 1 && width >= 700 ? root.visibleSessions.length : 1
                    rowSpacing: 4
                    columnSpacing: 4

                    Repeater {
                        id: chatPages
                        model: Ai.sessionModel
                        delegate: Loader {
                            id: pageLoader
                            required property AiSession sessionObject
                            readonly property AiSession modelData: sessionObject
                            readonly property bool selected: Ai.activeSession === modelData
                            readonly property bool shown: root.visibleSessions.includes(modelData)
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            active: shown && root.active
                            visible: shown
                            opacity: selected ? 1 : 0.88
                            onSelectedChanged: {
                                if (selected) {
                                    if (item) root.currentPage = item;
                                }
                            }
                            onLoaded: {
                                if (selected) root.currentPage = item;
                            }
                            MouseArea {
                                anchors.fill: parent
                                enabled: root.visibleSessions.length > 1 && !pageLoader.selected
                                propagateComposedEvents: true
                                onClicked: {
                                    Ai.selectSession(pageLoader.modelData);
                                    Qt.callLater(root.focusSearchInput);
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: root.visibleSessions.length > 1 && pageLoader.selected
                                color: "transparent"
                                border.width: 1
                                border.color: Colors.primary
                                radius: Config.roundness
                                enabled: false
                                z: 1
                            }
                    sourceComponent: Item {
                        id: mainChatArea
                        readonly property AiSession session: pageLoader.modelData
                        Connections {
                            target: mainChatArea.session
                            function onCurrentChatIdChanged() { mainChatArea.retryIndex = -1; mainChatArea.messageLimit = 40; }
                        }
                        property int messageLimit: 40
                        readonly property int messageStart: Math.max(0, session.currentChat.length - messageLimit)
                        property bool restoringDraft: true
                        property alias input: inputField
                        property alias chat: chatView
                        objectName: "assistantChatPage_" + session.channelId

                        Component.onCompleted: {
                            inputField.text = session.inputDraft;
                            pendingAttachments = session.attachmentDraft.slice();
                            restoringDraft = false;
                        }
                        Connections {
                            target: mainChatArea.session
                            function onInputDraftChanged() {
                                if (inputField.text !== mainChatArea.session.inputDraft)
                                    inputField.text = mainChatArea.session.inputDraft;
                            }
                            function onAttachmentDraftChanged() {
                                if (JSON.stringify(mainChatArea.pendingAttachments) !== JSON.stringify(mainChatArea.session.attachmentDraft))
                                    mainChatArea.pendingAttachments = mainChatArea.session.attachmentDraft.slice();
                            }
                        }
                        anchors.fill: parent

                        property list<var> pendingAttachments: []
                        onPendingAttachmentsChanged: {
                            if (restoringDraft) return;
                            mainChatArea.session.attachmentDraft = pendingAttachments.slice();
                            mainChatArea.session.bridgeDirty = true;
                        }

                        function addAttachment(mimeType, base64Data, fileName) {
                            let list = pendingAttachments.slice();
                            list.push({
                                type: "image",
                                mimeType: mimeType,
                                base64: base64Data,
                                name: fileName
                            });
                            pendingAttachments = list;
                        }

                        function normalizeFilePath(path) {
                            let p = path ? path.trim() : "";
                            if (p.startsWith("file://"))
                                p = p.substring(7);
                            try {
                                p = decodeURIComponent(p);
                            } catch (e) {
                            }
                            return p;
                        }

                        function fileMimeForPath(path) {
                            let ext = path.split(".").pop().toLowerCase();
                            let mimeMap = {
                                png: "image/png",
                                jpg: "image/jpeg",
                                jpeg: "image/jpeg",
                                gif: "image/gif",
                                webp: "image/webp",
                                bmp: "image/bmp"
                            };
                            return mimeMap[ext] || "";
                        }

                        function addAttachmentFromFile(path) {
                            let filePath = normalizeFilePath(path);
                            if (!filePath)
                                return;
                            let mimeType = fileMimeForPath(filePath);
                            if (!mimeType) {
                                mainChatArea.session.pushSystemMessage("Only image files are supported for attachments.");
                                return;
                            }
                            attachmentReadProcess.filePath = filePath;
                            attachmentReadProcess.mimeType = mimeType;
                            attachmentReadProcess.fileName = filePath.split("/").pop();
                            attachmentReadProcess.running = true;
                        }

                        function addAttachmentsFromUriList(text) {
                            let lines = text.split("\n");
                            for (let i = 0; i < lines.length; i++) {
                                let line = lines[i].trim();
                                if (line === "" || line.startsWith("#"))
                                    continue;
                                addAttachmentFromFile(line);
                            }
                        }

                        function pasteClipboardTypes(text) {
                            let types = text.trim().split("\n").map(type => type.trim());
                            let imageType = types.find(type => type.startsWith("image/"));
                            if (imageType) {
                                clipboardImageProcess.mimeType = imageType;
                                clipboardImageProcess.running = true;
                            } else if (types.indexOf("text/uri-list") !== -1) {
                                clipboardUrisProcess.running = true;
                            } else {
                                inputField.paste();
                            }
                        }

                        function removeAttachment(index) {
                            let list = pendingAttachments.slice();
                            list.splice(index, 1);
                            pendingAttachments = list;
                        }

                        function clearAttachments() {
                            pendingAttachments = [];
                        }
                        StyledRect {
                            id: historyPage
                            anchors.fill: parent
                            variant: "bg"
                            visible: root.menuExpanded
                            opacity: root.menuExpanded ? 1 : 0
                            z: 10

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: Config.animDuration
                                }
                            }

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: 16
                                spacing: 8

                                StyledText {
                                    renderType: Text.NativeRendering
                                    font.hintingPreference: Font.PreferFullHinting
                                    text: "Chat History"
                                    color: Colors.overSurface
                                    font.family: Styling.displayFont
                                    font.pixelSize: Styling.fontSize(4)
                                    font.weight: Font.Bold
                                }

                                ListView {
                                    id: historyList
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    clip: true
                                    model: mainChatArea.session.chatHistory
                                    spacing: 4

                                    delegate: Button {
                                        width: historyList.width
                                        height: 48
                                        flat: true

                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 8

                                            Column {
                                                Layout.fillWidth: true
                                                Layout.alignment: Qt.AlignVCenter

                                                StyledText {
                                                    renderType: Text.NativeRendering
                                                    font.hintingPreference: Font.PreferFullHinting
                                                    text: modelData.title || "New Chat"
                                                    color: mainChatArea.session.currentChatId === modelData.id ? Styling.srItem("primary") : Colors.overSurface
                                                    font.family: Config.theme.font
                                                    font.pixelSize: Styling.fontSize(0)
                                                    font.weight: Font.Medium
                                                    elide: Text.ElideRight
                                                    width: parent.width
                                                }

                                                StyledText {
                                                    renderType: Text.NativeRendering
                                                    font.hintingPreference: Font.PreferFullHinting
                                                    text: {
                                                        let date = new Date(parseInt(modelData.id));
                                                        return date.toLocaleString(Qt.locale(), "MMM dd, hh:mm a");
                                                    }
                                                    color: mainChatArea.session.currentChatId === modelData.id ? Styling.srItem("primary") : Colors.outline
                                                    font.family: Config.theme.font
                                                    font.pixelSize: Styling.fontSize(-3)
                                                    elide: Text.ElideRight
                                                    width: parent.width
                                                }
                                            }

                                            Button {
                                                visible: parent.parent.hovered
                                                flat: true
                                                Layout.preferredWidth: 28
                                                Layout.preferredHeight: 28

                                                contentItem: StyledText {
                                                    text: Icons.trash
                                                    font.family: Icons.font
                                                    color: parent.hovered ? Colors.error : Colors.outline
                                                    font.pixelSize: Styling.fontSize(0)
                                                    horizontalAlignment: Text.AlignHCenter
                                                    verticalAlignment: Text.AlignVCenter
                                                }

                                                background: null
                                                onClicked: mainChatArea.session.deleteChat(modelData.id)
                                            }
                                        }

                                        background: StyledRect {
                                            variant: mainChatArea.session.currentChatId === modelData.id ? "focus" : (parent.hovered ? "surfaceVariant" : "transparent")
                                            radius: Styling.radius(6)
                                        }

                                        onClicked: {
                                            Ai.openChat(modelData.id);
                                            root.menuExpanded = false;
                                        }
                                    }
                                }
                            }
                        }
                        property int retryIndex: -1
                        property string username: ""

                        Process {
                            running: true
                            command: ["whoami"]
                            stdout: StdioCollector {
                                onStreamFinished: {
                                    let user = text.trim();
                                    if (user) {
                                        mainChatArea.username = user.charAt(0).toUpperCase() + user.slice(1);
                                    }
                                }
                            }
                        }

                        Process {
                            id: zenityProcess
                            command: ["zenity", "--file-selection", "--file-filter=Images | *.png *.jpg *.jpeg *.gif *.webp *.bmp", "--file-filter=All files | *"]
                            stdout: StdioCollector {
                                onStreamFinished: {
                                    let filePath = text.trim();
                                    if (filePath.length > 0)
                                        mainChatArea.addAttachmentFromFile(filePath);
                                }
                            }
                        }

                        Process {
                            id: attachmentReadProcess
                            property string filePath: ""
                            property string mimeType: ""
                            property string fileName: ""
                            command: ["bash", "-c", "/usr/bin/base64 -w 0 '" + filePath.replace(/'/g, "'\\''") + "'"]
                            stdout: StdioCollector {
                                onStreamFinished: {
                                    let data = text.trim();
                                    if (data.length > 0)
                                        mainChatArea.addAttachment(attachmentReadProcess.mimeType, data, attachmentReadProcess.fileName);
                                    else if (attachmentReadProcess.filePath.length > 0)
                                        mainChatArea.session.pushSystemMessage("Failed to read attachment data.");
                                }
                            }
                            stderr: StdioCollector {
                                id: attachmentReadStderr
                            }
                            onExited: exitCode => {
                                if (exitCode !== 0) {
                                    let errorText = attachmentReadStderr.text.trim();
                                    mainChatArea.session.pushSystemMessage("Failed to read attachment: " + (errorText.length > 0 ? errorText : "unknown error"));
                                }
                            }
                        }

                        Process {
                            id: clipboardTypesProcess
                            command: ["wl-paste", "--list-types"]
                            stdout: StdioCollector {
                                onStreamFinished: {
                                    mainChatArea.pasteClipboardTypes(text);
                                }
                            }
                            stderr: StdioCollector {
                                id: clipboardTypesStderr
                            }
                            onExited: exitCode => {
                                if (exitCode !== 0) {
                                    let err = clipboardTypesStderr.text.trim();
                                    mainChatArea.session.pushSystemMessage("Clipboard read failed: " + (err.length > 0 ? err : "unknown error"));
                                }
                            }
                        }

                        Process {
                            id: clipboardImageProcess
                            property string mimeType: ""
                            command: ["bash", "-c", "wl-paste --type \"$1\" 2>/dev/null | /usr/bin/base64 -w 0", "sh", mimeType]
                            stdout: StdioCollector {
                                onStreamFinished: {
                                    let data = text.trim();
                                    if (data.length > 0) {
                                        let ext = clipboardImageProcess.mimeType.split("/")[1] || "png";
                                        mainChatArea.addAttachment(clipboardImageProcess.mimeType, data, "clipboard." + ext);
                                    } else {
                                        mainChatArea.session.pushSystemMessage("Clipboard image read returned no data.");
                                    }
                                }
                            }
                            stderr: StdioCollector {
                                id: clipboardImageStderr
                            }
                            onExited: exitCode => {
                                if (exitCode !== 0) {
                                    let err = clipboardImageStderr.text.trim();
                                    mainChatArea.session.pushSystemMessage("Clipboard image read failed: " + (err.length > 0 ? err : "unknown error"));
                                }
                            }
                        }

                        Process {
                            id: clipboardUrisProcess
                            command: ["wl-paste", "--type", "text/uri-list"]
                            stdout: StdioCollector {
                                onStreamFinished: {
                                    let data = text.trim();
                                    if (data.length > 0)
                                        mainChatArea.addAttachmentsFromUriList(data);
                                    else
                                        mainChatArea.session.pushSystemMessage("Clipboard file list is empty.");
                                }
                            }
                            stderr: StdioCollector {
                                id: clipboardUrisStderr
                            }
                            onExited: exitCode => {
                                if (exitCode !== 0) {
                                    let err = clipboardUrisStderr.text.trim();
                                    mainChatArea.session.pushSystemMessage("Clipboard file read failed: " + (err.length > 0 ? err : "unknown error"));
                                }
                            }
                        }
                        property bool isWelcome: mainChatArea.session.currentChat.length === 0

                        StyledText {
                            objectName: "assistantWelcomeMessage"
                            anchors.left: inputContainer.left
                            anchors.right: inputContainer.right
                            anchors.bottom: inputContainer.top
                            anchors.bottomMargin: 24
                            visible: mainChatArea.isWelcome
                            renderType: Text.NativeRendering
                            font.hintingPreference: Font.PreferFullHinting
                            text: "Hello, <font color='" + Styling.srItem("overprimary") + "'>" + mainChatArea.username + "</font>."
                            font.family: Styling.displayFont
                            font.pixelSize: Styling.fontSize(18)
                            font.weight: Font.Bold
                            textFormat: Text.StyledText
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.NoWrap
                            elide: Text.ElideRight
                            color: Colors.overBackground
                        }

                        ColumnLayout {
                            anchors.fill: parent
                            spacing: 8

                            RowLayout {
                                Layout.fillWidth: true
                                height: 40

                                StyledText {
                                    renderType: Text.NativeRendering
                                    font.hintingPreference: Font.PreferFullHinting
                                    text: mainChatArea.session.currentModel ? mainChatArea.session.currentModel.name : ""
                                    color: Colors.overBackground
                                    font.family: Config.theme.font
                                    font.pixelSize: Styling.fontSize(2)
                                    font.weight: Font.Bold
                                }

                                Item {
                                    Layout.fillWidth: true
                                }

                                visible: false
                            }

                            Flickable {
                                id: openCodeView
                                objectName: "assistantOpenCodeActivity"
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.bottomMargin: inputContainer.height + 24
                                visible: mainChatArea.session.usesOpenCodeModes && mainChatArea.session.activityTab === 1
                                clip: true
                                contentWidth: width
                                contentHeight: openCodeColumn.height + 16
                                boundsBehavior: Flickable.StopAtBounds
                                AssistantScrollHandler {}
                                ScrollBar.vertical: ScrollBar {}

                                Column {
                                    id: openCodeColumn
                                    // Centered like the chat column.
                                    x: (openCodeView.width - width) / 2
                                    y: 8
                                    width: Math.max(0, Math.min(1000, openCodeView.width - 24))
                                    spacing: 10

                                    StyledText {
                                        width: parent.width
                                        visible: mainChatArea.session.openCodeRuns.length === 0
                                        text: "No OpenCode runs yet. When " + (mainChatArea.session.isPlannerOpenCode ? mainChatArea.session.plannerName : "the session model") + " hands work to OpenCode, the run and its output appear here."
                                        color: Colors.outline
                                        wrapMode: Text.Wrap
                                        font.pixelSize: Styling.fontSize(-1)
                                    }

                                    AssistantOpenCodeLog {
                                        width: openCodeColumn.width
                                        runs: mainChatArea.session.openCodeRuns
                                    }

                                    Repeater {
                                        model: mainChatArea.session.openCodeRuns
                                        delegate: AssistantOpenCodeRun {
                                            width: openCodeColumn.width
                                            session: mainChatArea.session
                                        }
                                    }
                                }
                            }

                            Flickable {
                                objectName: "assistantActivityViewport"
                                Layout.fillWidth: true
                                Layout.preferredHeight: Math.min(activityCard.implicitHeight, Math.max(64, parent.height * 0.4))
                                visible: activityCard.visible
                                contentWidth: width
                                contentHeight: activityCard.implicitHeight
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                AssistantScrollHandler {}
                                ScrollBar.vertical: ScrollBar {}
                                AssistantActivity {
                                    id: activityCard
                                    session: mainChatArea.session
                                    width: parent.width
                                }
                            }

                            Flickable {
                                id: chatView
                                visible: !mainChatArea.isWelcome && !(mainChatArea.session.usesOpenCodeModes && mainChatArea.session.activityTab === 1)
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                contentWidth: width
                                contentHeight: messageColumn.height + 16 + inputContainer.height + 40
                                flickableDirection: Flickable.VerticalFlick
                                boundsBehavior: Flickable.StopAtBounds
                                AssistantScrollHandler {}
                                property bool followBottom: true
                                property real messageLayoutWidth: 0
                                // ponytail: defer history wrapping during resize; virtualize history if settling remains slow.
                                onWidthChanged: {
                                    if (messageLayoutWidth <= 0)
                                        messageLayoutWidth = width;
                                    else
                                        messageReflowTimer.restart();
                                }
                                Timer {
                                    id: messageReflowTimer
                                    interval: 120
                                    onTriggered: chatView.messageLayoutWidth = chatView.width
                                }

                                onContentHeightChanged: {
                                    if (followBottom)
                                        chatScrollTimer.restart();
                                }
                                onHeightChanged: {
                                    if (followBottom)
                                        chatScrollTimer.restart();
                                }
                                onMovementStarted: followBottom = false
                                onMovementEnded: {
                                    followBottom = contentY >= Math.max(0, contentHeight - height) - 40;
                                }

                                Timer {
                                    id: chatScrollTimer
                                    interval: 0
                                    onTriggered: {
                                        if (chatView.followBottom && !chatView.moving)
                                            chatView.contentY = Math.max(0, chatView.contentHeight - chatView.height);
                                    }
                                }

                                Column {
                                    id: messageColumn
                                    objectName: "assistantConversation"
                                    x: (chatView.width - width) / 2
                                    y: 16
                                    width: Math.max(0, Math.min(1000, chatView.messageLayoutWidth - 32))
                                    spacing: 16

                                    Button {
                                        objectName: "assistantLoadEarlier"
                                        text: "Load earlier messages (" + mainChatArea.messageStart + ")"
                                        visible: mainChatArea.messageStart > 0
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        onClicked: {
                                            const oldHeight = chatView.contentHeight;
                                            const oldY = chatView.contentY;
                                            chatView.followBottom = false;
                                            mainChatArea.messageLimit += 40;
                                            Qt.callLater(() => chatView.contentY = oldY + chatView.contentHeight - oldHeight);
                                        }
                                    }

                                    Repeater {
                                        // Construct recent messages only; keep their widgets stable during streaming.
                                        model: mainChatArea.session.currentChat.length

                                        delegate: Loader {
                                            id: messageLoader
                                            required property int index
                                            active: index >= mainChatArea.messageStart
                                            visible: active
                                            sourceComponent: Item {
                                            id: messageDelegate
                                            objectName: "assistantMessage_" + mainChatArea.session.channelId + "_" + index
                                            readonly property int index: messageLoader.index
                                            readonly property var modelData: mainChatArea.session.currentChat[index] || {}

                                            readonly property string interactionKey: JSON.stringify([
                                                mainChatArea.session.currentChatId,
                                                modelData.id ?? modelData.messageId ?? index
                                            ])
                                            onInteractionKeyChanged: {
                                                isEditing = false;
                                                retryMode = false;
                                                toolExpanded = false;
                                                toolDetailsExpanded = false;
                                            }

                                            property bool isUser: modelData.role === "user"
                                            property bool isToolResult: modelData.role === "function"
                                            property bool isSystem: modelData.role === "system" || isToolResult
                                            property bool isEditing: false
                                            property bool retryMode: false
                                            property bool toolExpanded: false
                                            property bool toolDetailsExpanded: false
                                            readonly property bool compactTool: !!modelData.functionCall && modelData.functionPending !== true && !toolDetailsExpanded

                                            readonly property string toolResultTitle: {
                                                if (!isToolResult)
                                                    return "";
                                                let c = (modelData.content || "").toLowerCase();
                                                if (c.indexOf("cancelled") === 0 || c.indexOf("superseded") === 0)
                                                    return "Cancelled";
                                                let n = modelData.name || "";
                                                if (n === "run_shell_command")
                                                    return "Ran command";
                                                return n || "Tool result";
                                            }
                                            readonly property string toolResultDetail: {
                                                if (!isToolResult)
                                                    return "";
                                                let a = modelData.toolArgs || {};
                                                if (modelData.name === "run_shell_command" && a.command)
                                                    return a.command;
                                                let c = (modelData.content || "").trim();
                                                let line = c.split("\n")[0] || "";
                                                return line.length > 80 ? line.substring(0, 80) + "…" : line;
                                            }

                                            width: messageColumn.width
                                            height: bubbleArea.height + 8

                                            Row {
                                                anchors.left: parent.left
                                                anchors.right: parent.right
                                                anchors.margins: 10
                                                layoutDirection: (isUser && !isSystem) ? Qt.RightToLeft : Qt.LeftToRight
                                                spacing: 12

                                                MouseArea {
                                                    id: bubbleArea
                                                    // Full row width so bubbles can use most of the sidebar (no avatar column).
                                                    width: parent.width
                                                    height: Math.max(bubble.height, 32) + (modelIndicator.visible ? modelIndicator.implicitHeight + 4
                                                        : autoModelIndicator.visible ? autoModelIndicator.implicitHeight + 4 : 0)
                                                    hoverEnabled: true
                                                    acceptedButtons: Qt.NoButton
                                                    // Action rail (edit / copy / regenerate):
                                                    // short bubbles → horizontal row; tall replies → vertical stack.
                                                    Grid {
                                                        id: actionRail
                                                        readonly property bool horizontal: !messageDelegate.isEditing && bubble.height < 88
                                                        columns: horizontal ? 3 : 1
                                                        rows: horizontal ? 1 : 3
                                                        anchors.top: horizontal ? undefined : bubble.top
                                                        anchors.topMargin: 4
                                                        anchors.verticalCenter: horizontal ? bubble.verticalCenter : undefined
                                                        anchors.left: isUser ? undefined : bubble.right
                                                        anchors.right: isUser ? bubble.left : undefined
                                                        anchors.leftMargin: 8
                                                        anchors.rightMargin: 8
                                                        spacing: 4
                                                        flow: horizontal ? Grid.LeftToRight : Grid.TopToBottom
                                                        layoutDirection: isUser ? Qt.RightToLeft : Qt.LeftToRight
                                                        visible: bubbleArea.containsMouse || messageDelegate.isEditing
                                                        z: 2

                                                        Button {
                                                            width: 24
                                                            height: 24
                                                            flat: true
                                                            padding: 0
                                                            visible: !isSystem && mainChatArea.session.supportsMessageEditing

                                                            property bool isHovered: hovered

                                                            contentItem: StyledText {
                                                                text: messageDelegate.isEditing ? Icons.accept : Icons.edit
                                                                font.family: Icons.font
                                                                color: parent.down ? Colors.overPrimary : (parent.isHovered ? Colors.overSurface : Colors.overSurface)
                                                                horizontalAlignment: Text.AlignHCenter
                                                                verticalAlignment: Text.AlignVCenter
                                                            }

                                                            background: StyledRect {
                                                                variant: parent.down ? "primary" : (parent.isHovered ? "focus" : "common")
                                                                radius: Styling.radius(4)
                                                            }

                                                            onClicked: {
                                                                if (messageDelegate.isEditing) {
                                                                    mainChatArea.session.updateMessage(index, bubbleContentText.text);
                                                                    messageDelegate.isEditing = false;
                                                                } else {
                                                                    messageDelegate.isEditing = true;
                                                                    bubbleContentText.forceActiveFocus();
                                                                    bubbleContentText.cursorPosition = bubbleContentText.text.length;
                                                                }
                                                            }
                                                        }

                                                        Button {
                                                            width: 24
                                                            height: 24
                                                            flat: true
                                                            padding: 0
                                                            visible: !messageDelegate.isEditing

                                                            property bool isHovered: hovered

                                                            contentItem: StyledText {
                                                                text: Icons.copy
                                                                font.family: Icons.font
                                                                color: parent.down ? Colors.overPrimary : (parent.isHovered ? Colors.overSurface : Colors.overSurface)
                                                                horizontalAlignment: Text.AlignHCenter
                                                                verticalAlignment: Text.AlignVCenter
                                                            }

                                                            background: StyledRect {
                                                                variant: parent.down ? "primary" : (parent.isHovered ? "focus" : "common")
                                                                radius: Styling.radius(4)
                                                            }

                                                            onClicked: {
                                                                // Cap huge tool dumps before copying.
                                                                let text = modelData.content || "";
                                                                if (text.length > 8000)
                                                                    text = text.substring(0, 8000) + "\n…";
                                                                let p = Qt.createQmlObject('import Quickshell; import Quickshell.Io; Process { stdinEnabled: true; command: ["wl-copy"] }', parent);
                                                                p.onExited.connect(() => p.destroy());
                                                                p.running = true;
                                                                p.write(text);
                                                            }
                                                        }

                                                        Button {
                                                            visible: !isUser && !isSystem && !messageDelegate.isEditing && mainChatArea.session.supportsRegeneration && (!mainChatArea.session.isBusy || mainChatArea.session.taskOutcome === "Negative" || mainChatArea.session.taskOutcome === "Hung")
                                                            width: 24
                                                            height: 24
                                                            flat: true
                                                            padding: 0

                                                            property bool isHovered: hovered

                                                            contentItem: StyledText {
                                                                text: Icons.arrowCounterClockwise
                                                                font.family: Icons.font
                                                                color: parent.down ? Colors.overPrimary : (parent.isHovered ? Colors.overSurface : Colors.overSurface)
                                                                horizontalAlignment: Text.AlignHCenter
                                                                verticalAlignment: Text.AlignVCenter
                                                            }

                                                            background: StyledRect {
                                                                variant: parent.down ? "primary" : (parent.isHovered ? "focus" : "common")
                                                                radius: Styling.radius(4)
                                                            }

                                                            onClicked: mainChatArea.session.regenerateResponse(index)
                                                        }
                                                    }

                                                    StyledRect {
                                                        id: bubble
                                                        // Wrapped content derives its width from this bubble.
                                                        // Sizing the bubble from that content's implicitWidth
                                                        // creates a layout cycle that can stall ListView polish.
                                                        width: Math.max(0, messageDelegate.width - (isSystem ? 20 : 40))
                                                        height: bubbleContent.implicitHeight + (messageDelegate.compactTool ? 8 : 24)

                                                        anchors.right: isUser ? parent.right : undefined
                                                        anchors.left: isUser ? undefined : parent.left

                                                        // User = primary; assistant = surface (better contrast than secondary on dark themes)
                                                        variant: isSystem ? "internalbg" : (isUser ? "primary" : "surface")
                                                        radius: Config.roundness
                                                        border.width: messageDelegate.isEditing ? Config.controlBorderWidth : 0
                                                        border.color: Styling.srItem("overprimary")

                                                        readonly property color contentColor: isSystem
                                                            ? Colors.outline
                                                            : (isUser ? bubble.itemColor : Colors.overSurface)

                                                        ColumnLayout {
                                                            id: bubbleContent
                                                            anchors.centerIn: parent
                                                            width: parent.width - 32
                                                            spacing: 8

                                                            // ── Tool result: compact chip (expand for raw output) ──
                                                            ColumnLayout {
                                                                Layout.fillWidth: true
                                                                visible: messageDelegate.isToolResult
                                                                spacing: 6

                                                                MouseArea {
                                                                    Layout.fillWidth: true
                                                                    Layout.preferredHeight: toolChipRow.implicitHeight
                                                                    cursorShape: Qt.PointingHandCursor
                                                                    onClicked: messageDelegate.toolExpanded = !messageDelegate.toolExpanded

                                                                    RowLayout {
                                                                        id: toolChipRow
                                                                        anchors.left: parent.left
                                                                        anchors.right: parent.right
                                                                        spacing: 8

                                                                        StyledText {
                                                                            text: Icons.terminal
                                                                            font.family: Icons.font
                                                                            font.pixelSize: Styling.fontSize(0)
                                                                            color: Styling.srItem("overprimary")
                                                                        }

                                                                        ColumnLayout {
                                                                            Layout.fillWidth: true
                                                                            spacing: 1

                                                                            StyledText {
                                                                                renderType: Text.NativeRendering
                                                                                Layout.fillWidth: true
                                                                                text: messageDelegate.toolResultTitle
                                                                                color: Colors.overSurface
                                                                                font.family: Config.theme.font
                                                                                font.pixelSize: Styling.fontSize(-1)
                                                                                font.weight: Font.Medium
                                                                                elide: Text.ElideRight
                                                                            }

                                                                            StyledText {
                                                                                renderType: Text.NativeRendering
                                                                                Layout.fillWidth: true
                                                                                visible: messageDelegate.toolResultDetail.length > 0
                                                                                text: messageDelegate.toolResultDetail
                                                                                color: Colors.outline
                                                                                font.family: Config.theme.font
                                                                                font.pixelSize: Styling.fontSize(-3)
                                                                                elide: Text.ElideRight
                                                                            }
                                                                        }

                                                                        StyledText {
                                                                            text: messageDelegate.toolExpanded ? Icons.caretUp : Icons.caretDown
                                                                            font.family: Icons.font
                                                                            font.pixelSize: Styling.fontSize(-2)
                                                                            color: Colors.outline
                                                                        }
                                                                    }
                                                                }

                                                                StyledRect {
                                                                    Layout.fillWidth: true
                                                                    visible: messageDelegate.toolExpanded
                                                                    variant: "surface"
                                                                    color: Colors.surface
                                                                    radius: Styling.radius(6)
                                                                    implicitHeight: Math.min(toolResultScroll.contentHeight + 12, 180)

                                                                    Flickable {
                                                                        id: toolResultScroll
                                                                        anchors.fill: parent
                                                                        anchors.margins: 6
                                                                        contentWidth: width
                                                                        contentHeight: toolResultText.implicitHeight
                                                                        clip: true
                                                                        boundsBehavior: Flickable.StopAtBounds
                                                                        AssistantScrollHandler {}
                                                                        flickableDirection: Flickable.VerticalFlick

                                                                        TextEdit {
                                                                            id: toolResultText
                                                                            width: toolResultScroll.width
                                                                            renderType: Text.NativeRendering
                                                                            font.hintingPreference: Font.PreferFullHinting
                                                                            text: messageDelegate.isToolResult && messageDelegate.toolExpanded
                                                                                ? (modelData.content || "") : ""
                                                                            textFormat: Text.PlainText
                                                                            color: Colors.outline
                                                                            font.family: "Monospace"
                                                                            font.pixelSize: Styling.fontSize(-3)
                                                                            wrapMode: Text.WrapAnywhere
                                                                            readOnly: true
                                                                            selectByMouse: true
                                                                        }
                                                                    }
                                                                }
                                                            }

                                                            // ── Normal message body (not tool results) ──
                                                            ColumnLayout {
                                                                id: messageBody
                                                                Layout.fillWidth: true
                                                                visible: !messageDelegate.isToolResult && !messageDelegate.isEditing && !bubbleContentText.visible && (modelData.content || "").trim().length > 0
                                                                spacing: 8

                                                                readonly property bool streaming: mainChatArea.session.isBusy && mainChatArea.session.activeAssistantIndex === messageDelegate.index
                                                                readonly property list<var> segments: {
                                                                    // Avoid laying out collapsed tool output as hidden markdown.
                                                                    if (messageDelegate.isToolResult || messageDelegate.isEditing)
                                                                        return [];
                                                                    let txt = messageDelegate.modelData.content || "";
                                                                    if (streaming)
                                                                        return [{type: "text", content: txt, language: ""}];
                                                                    let parts = [];
                                                                    let regex = /```(\w*)\n([\s\S]*?)```/g;
                                                                    let lastIndex = 0;
                                                                    let match;
                                                                    while ((match = regex.exec(txt)) !== null) {
                                                                        if (match.index > lastIndex) {
                                                                            parts.push({
                                                                                type: "text",
                                                                                content: txt.substring(lastIndex, match.index),
                                                                                language: ""
                                                                            });
                                                                        }
                                                                        parts.push({
                                                                            type: "code",
                                                                            content: match[2].trim(),
                                                                            language: match[1] || "text"
                                                                        });
                                                                        lastIndex = regex.lastIndex;
                                                                    }
                                                                    if (lastIndex < txt.length) {
                                                                        parts.push({
                                                                            type: "text",
                                                                            content: txt.substring(lastIndex),
                                                                            language: ""
                                                                        });
                                                                    }
                                                                    return parts;
                                                                }
                                                                Repeater {
                                                                    model: messageBody.segments.length

                                                                    delegate: Loader {
                                                                        required property int index
                                                                        Layout.fillWidth: true
                                                                        sourceComponent: segment.type === 'code' ? codeComponent : textComponent

                                                                        readonly property var segment: messageBody.segments[index] || { type: "text", content: "", language: "" }

                                                                        Component {
                                                                            id: textComponent
                                                                            TextEdit {
                                                                                renderType: Text.NativeRendering
                                                                                font.hintingPreference: Font.PreferFullHinting
                                                                                width: bubbleContent.width
                                                                                text: segment.content
                                                                                textFormat: messageBody.streaming ? Text.PlainText : Text.MarkdownText
                                                                                color: bubble.contentColor
                                                                                font.family: Config.theme.font
                                                                                font.pixelSize: Styling.fontSize(0)
                                                                                wrapMode: Text.Wrap
                                                                                readOnly: true
                                                                                selectByMouse: true

                                                                                onLinkActivated: link => Qt.openUrlExternally(link)
                                                                            }
                                                                        }

                                                                        Component {
                                                                            id: codeComponent
                                                                            CodeBlock {
                                                                                width: bubbleContent.width
                                                                                code: segment.content
                                                                                language: segment.language
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }

                                                            TextEdit {
                                                                renderType: Text.NativeRendering
                                                                font.hintingPreference: Font.PreferFullHinting
                                                                id: bubbleContentText
                                                                Layout.fillWidth: true
                                                                text: messageDelegate.isEditing && !messageDelegate.isToolResult
                                                                    ? (modelData.content || "") : ""
                                                                textFormat: Text.PlainText
                                                                color: bubble.contentColor
                                                                font.family: Config.theme.font
                                                                font.pixelSize: Styling.fontSize(0)
                                                                wrapMode: Text.Wrap
                                                                readOnly: !messageDelegate.isEditing
                                                                selectByMouse: true
                                                                visible: messageDelegate.isEditing && !messageDelegate.isToolResult
                                                            }

                                                            // ── Pending / active tool call on assistant message ──
                                                            Pane {
                                                                visible: modelData.functionCall !== undefined && !messageDelegate.isToolResult
                                                                Layout.fillWidth: true
                                                                padding: messageDelegate.compactTool ? 4 : 8
                                                                background: Rectangle {
                                                                    radius: Math.max(0, Config.roundness)
                                                                    color: "transparent"
                                                                    border.width: 0
                                                                }
                                                                contentItem: ColumnLayout {
                                                                    id: toolApprovalContent
                                                                    spacing: 6

                                                                    readonly property string toolName: modelData.functionCall ? (modelData.functionCall.name || "") : ""
                                                                    readonly property string toolDetail: {
                                                                        if (!modelData.functionCall || !modelData.functionCall.args)
                                                                            return "";
                                                                        let a = modelData.functionCall.args;
                                                                        if (a.command)
                                                                            return a.command;
                                                                        try {
                                                                            return JSON.stringify(a);
                                                                        } catch (e) {
                                                                            return String(a);
                                                                        }
                                                                    }
                                                                    readonly property string toolTitle: {
                                                                        if (modelData.functionPending === true)
                                                                            return "Approval needed";
                                                                        if (modelData.functionApproved === true)
                                                                            return modelData.toolStatus === "completed" ? "Tool completed" : "Tool approved";
                                                                        if (modelData.functionApproved === false)
                                                                            return "Tool rejected";
                                                                        return toolName || "Tool";
                                                                    }

                                                                    Rectangle {
                                                                        Layout.fillWidth: true
                                                                        height: 1
                                                                        color: Colors.outline
                                                                        opacity: 0.2
                                                                        visible: (modelData.content || "").trim().length > 0
                                                                    }

                                                                    RowLayout {
                                                                        Layout.fillWidth: true
                                                                        spacing: 8

                                                                        StyledText {
                                                                            text: Icons.terminal
                                                                            font.family: Icons.font
                                                                            font.pixelSize: Styling.fontSize(0)
                                                                            color: Colors.primary
                                                                        }

                                                                        ColumnLayout {
                                                                            Layout.fillWidth: true
                                                                            spacing: 1

                                                                            StyledText {
                                                                                renderType: Text.NativeRendering
                                                                                Layout.fillWidth: true
                                                                                text: toolApprovalContent.toolTitle
                                                                                color: Colors.overSurface
                                                                                font.family: Config.theme.font
                                                                                font.pixelSize: Styling.fontSize(0)
                                                                                font.weight: Font.DemiBold
                                                                                elide: Text.ElideRight
                                                                            }

                                                                            StyledText {
                                                                                renderType: Text.NativeRendering
                                                                                Layout.fillWidth: true
                                                                                visible: toolApprovalContent.toolDetail.length > 0 && (modelData.functionPending === true || messageDelegate.toolDetailsExpanded)
                                                                                text: toolApprovalContent.toolDetail
                                                                                objectName: "assistantToolCommand_" + index
                                                                                color: Colors.outline
                                                                                font.family: "Monospace"
                                                                                font.pixelSize: Styling.fontSize(-2)
                                                                                wrapMode: Text.WrapAnywhere
                                                                                elide: Text.ElideRight
                                                                            }
                                                                        }
                                                                        Button {
                                                                            objectName: "assistantToolDetails_" + index
                                                                            visible: modelData.functionPending !== true && toolApprovalContent.toolDetail.length > 0
                                                                            flat: true
                                                                            implicitHeight: 28
                                                                            padding: 4
                                                                            text: messageDelegate.toolDetailsExpanded ? "Hide details" : "Details"
                                                                            onClicked: messageDelegate.toolDetailsExpanded = !messageDelegate.toolDetailsExpanded
                                                                            contentItem: StyledText {
                                                                                text: parent.text
                                                                                color: Colors.primary
                                                                                font.pixelSize: Styling.fontSize(-2)
                                                                                horizontalAlignment: Text.AlignHCenter
                                                                                verticalAlignment: Text.AlignVCenter
                                                                            }
                                                                            background: StyledRect {
                                                                                variant: parent.hovered || parent.activeFocus ? "focus" : "transparent"
                                                                                radius: Styling.radius(4)
                                                                            }
                                                                        }
                                                                    }

                                                                    RowLayout {
                                                                        visible: modelData.functionPending === true
                                                                        Layout.alignment: Qt.AlignRight
                                                                        spacing: 8

                                                                        Button {
                                                                            text: "Reject"
                                                                            implicitHeight: 36
                                                                            leftPadding: 16
                                                                            rightPadding: 16
                                                                            highlighted: true
                                                                            flat: true
                                                                            onClicked: mainChatArea.session.rejectCommand(index)

                                                                            background: Rectangle {
                                                                                color: Qt.alpha(Colors.error, parent.down ? 0.18 : parent.hovered ? 0.12 : 0.05)
                                                                                border.width: Config.controlBorderWidth
                                                                                border.color: Qt.alpha(Colors.error, 0.22)
                                                                                radius: Styling.radius(6)
                                                                            }

                                                                            contentItem: StyledText {
                                                                                text: parent.text
                                                                                color: Colors.error
                                                                                font.family: Config.theme.font
                                                                                horizontalAlignment: Text.AlignHCenter
                                                                                verticalAlignment: Text.AlignVCenter
                                                                            }
                                                                        }

                                                                        Button {
                                                                            text: "Approve  ↵"
                                                                            implicitHeight: 36
                                                                            leftPadding: 18
                                                                            rightPadding: 18
                                                                            highlighted: true
                                                                            flat: true
                                                                            onClicked: mainChatArea.session.approveCommand(index)

                                                                            background: StyledRect {
                                                                                variant: "primary"
                                                                                opacity: parent.down ? 0.75 : parent.hovered ? 1 : 0.9
                                                                                radius: Styling.radius(6)
                                                                            }

                                                                            contentItem: StyledText {
                                                                                text: parent.text
                                                                                color: Colors.overPrimary
                                                                                font.family: Config.theme.font
                                                                                horizontalAlignment: Text.AlignHCenter
                                                                                verticalAlignment: Text.AlignVCenter
                                                                            }
                                                                        }
                                                                    }
                                                                }
                                                            }
                                                        }
                                                    }

                                                    StyledText {
                                                        renderType: Text.NativeRendering
                                                        font.hintingPreference: Font.PreferFullHinting
                                                        id: modelIndicator
                                                        visible: !isUser && !isSystem && !modelData.functionCall && (modelData.model ? true : false)
                                                        text: retryMode ? "Retry with another model " + Icons.caretRight : (modelData.model || "")
                                                        color: Colors.outline
                                                        font.family: Config.theme.font
                                                        font.pixelSize: Styling.fontSize(-2)
                                                        font.weight: Font.Medium

                                                        anchors.top: bubble.bottom
                                                        anchors.topMargin: 4
                                                        anchors.left: bubble.left
                                                        anchors.leftMargin: 4

                                                        MouseArea {
                                                            anchors.fill: parent
                                                            cursorShape: Qt.PointingHandCursor

                                                            onClicked: {
                                                                if (retryMode) {
                                                                    mainChatArea.retryIndex = index;
                                                                    modelSelector.open();
                                                                    retryMode = false;
                                                                } else {
                                                                    retryMode = true;
                                                                    retryTimer.start();
                                                                }
                                                            }
                                                        }

                                                        Timer {
                                                            id: retryTimer
                                                            interval: 5000
                                                            onTriggered: retryMode = false
                                                        }
                                                    }

                                                    StyledText {
                                                        renderType: Text.NativeRendering
                                                        font.hintingPreference: Font.PreferFullHinting
                                                        id: autoModelIndicator
                                                        visible: isUser && !!modelData.autoModel
                                                        text: modelData.autoModel
                                                            ? "Auto: " + (modelData.autoModel.modelId || modelData.autoModel.presetId || "agent default")
                                                                + (modelData.autoModel.reason ? " — " + modelData.autoModel.reason : "")
                                                            : ""
                                                        color: Colors.outline
                                                        font.family: Config.theme.font
                                                        font.pixelSize: Styling.fontSize(-3)
                                                        elide: Text.ElideRight
                                                        horizontalAlignment: Text.AlignRight
                                                        width: Math.max(0, bubble.width - 4)

                                                        anchors.top: bubble.bottom
                                                        anchors.topMargin: 4
                                                        anchors.right: bubble.right
                                                        anchors.rightMargin: 4
                                                    }
                                                }
                                            }
                                            }
                                        }
                                    }

                                    AssistantQuestions {
                                        session: mainChatArea.session
                                        keyboardActive: root.wantsFocus && root.windowFocused
                                        onKeyboardFocusRequested: root.requestKeyboardFocus()
                                        width: messageColumn.width
                                    }

                                    Item {
                                        // This item belongs to the centered, width-capped conversation.
                                        width: messageColumn.width
                                        height: mainChatArea.session.isBusy ? Math.max(56, busyStatusRow.implicitHeight + 24) : 0
                                        visible: mainChatArea.session.isBusy

                                        RowLayout {
                                            id: busyStatusRow
                                            anchors.centerIn: parent
                                            width: Math.max(0, parent.width - 24)
                                            spacing: 12

                                            Row {
                                                spacing: 4

                                                Repeater {
                                                    model: 3

                                                    Rectangle {
                                                        width: 7
                                                        height: 7
                                                        radius: 4
                                                        color: Styling.srItem("overprimary")
                                                        opacity: 0.5

                                                        SequentialAnimation on opacity {
                                                            loops: Animation.Infinite
                                                            running: mainChatArea.session.isBusy

                                                            PauseAnimation {
                                                                duration: index * 200
                                                            }

                                                            PropertyAnimation {
                                                                to: 1
                                                                duration: 400
                                                            }

                                                            PropertyAnimation {
                                                                to: 0.5
                                                                duration: 400
                                                            }

                                                            PauseAnimation {
                                                                duration: 400 - (index * 200)
                                                            }
                                                        }
                                                    }
                                                }
                                            }

                                            Flickable {
                                                id: busyStatusScroll
                                                objectName: "assistantStatusScroll"
                                                Layout.fillWidth: true
                                                Layout.minimumWidth: 0
                                                Layout.preferredHeight: Math.min(112, busyStatusText.implicitHeight)
                                                contentWidth: width
                                                contentHeight: busyStatusText.implicitHeight
                                                clip: true
                                                boundsBehavior: Flickable.StopAtBounds
                                                AssistantScrollHandler {}
                                                onContentHeightChanged: {
                                                    if (!moving)
                                                        contentY = Math.max(0, contentHeight - height);
                                                }

                                                TextEdit {
                                                    id: busyStatusText
                                                    objectName: "assistantStatusText"
                                                    width: busyStatusScroll.width
                                                    text: mainChatArea.session.statusText || "Thinking through your request…"
                                                    textFormat: Text.PlainText
                                                    color: Colors.overSurface
                                                    font.family: Config.theme.font
                                                    font.pixelSize: Styling.fontSize(0)
                                                    wrapMode: TextEdit.Wrap
                                                    readOnly: true
                                                    selectByMouse: true
                                                }
                                            }

                                            Button {
                                                objectName: "assistantStopButton"
                                                Layout.minimumWidth: implicitWidth
                                                flat: true
                                                padding: 6
                                                onClicked: mainChatArea.session.cancelGeneration(true)

                                                contentItem: Row {
                                                    spacing: 4
                                                    StyledText {
                                                        text: Icons.stop
                                                        font.family: Icons.font
                                                        font.pixelSize: Styling.fontSize(-2)
                                                        color: Colors.overError
                                                        anchors.verticalCenter: parent.verticalCenter
                                                    }
                                                    StyledText {
                                                        text: "Stop"
                                                        font.family: Config.theme.font
                                                        font.pixelSize: Styling.fontSize(-2)
                                                        color: Colors.overError
                                                        anchors.verticalCenter: parent.verticalCenter
                                                    }
                                                }

                                                background: StyledRect {
                                                    variant: "error"
                                                    opacity: parent.hovered ? 0.35 : 0.18
                                                    radius: Styling.radius(6)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        ModelSelectorPopup {
                            id: modelSelector
                            parent: mainChatArea
                            agentSelection: true
                            objectName: "assistantModelSelectorPopup"

                            onModelSelected: {
                                if (mainChatArea.retryIndex > -1) {
                                    mainChatArea.session.regenerateResponse(mainChatArea.retryIndex);
                                    mainChatArea.retryIndex = -1;
                                }
                            }
                        }

                        Connections {
                            target: mainChatArea.session

                            function onChatModelChanged() {
                                if (chatView.followBottom)
                                    chatScrollTimer.restart();
                            }

                        }

                        Button {
                            objectName: "assistantJumpToBottom"
                            anchors.bottom: inputContainer.top
                            anchors.bottomMargin: 8
                            anchors.horizontalCenter: parent.horizontalCenter
                            width: 36
                            height: 36
                            z: 2
                            visible: chatView.visible && chatView.contentY < Math.max(0, chatView.contentHeight - chatView.height) - 40
                            flat: true
                            padding: 0
                            StyledToolTip {
                                show: parent.hovered
                                tooltipText: "Jump to bottom"
                            }
                            Accessible.name: "Jump to bottom"
                            contentItem: StyledText {
                                text: Icons.arrowDown
                                font.family: Icons.font
                                font.pixelSize: Styling.fontSize(2)
                                color: Colors.overSurface
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            background: StyledRect {
                                variant: parent.hovered ? "focus" : "pane"
                                radius: Styling.radius(18)
                            }
                            onClicked: {
                                chatView.followBottom = true;
                                chatView.contentY = Math.max(0, chatView.contentHeight - chatView.height);
                            }
                        }

                        Item {
                            id: inputContainer
                            objectName: "assistantComposer"
                            property int attachmentPreviewHeight: attachmentPreview.visible ? Math.min(attachmentPreview.contentHeight, 120) + 8 : 0
                            height: attachmentPreviewHeight + composerActions.implicitHeight + composerLayout.spacing
                                + Math.min(150, Math.max(48, inputField.contentHeight + 24))

                            anchors.bottom: parent.bottom
                            property real centerMargin: (parent.height / 2) - (height / 2)
                            anchors.bottomMargin: mainChatArea.isWelcome ? centerMargin : 20
                            anchors.horizontalCenter: parent.horizontalCenter

                            width: Math.max(0, Math.min(1000, parent.width - 32))

                            Behavior on anchors.bottomMargin {
                                NumberAnimation {
                                    duration: Config.animDuration
                                    easing.type: Easing.OutCubic
                                }
                            }

                            StyledRect {
                                id: inputStyledRect
                                anchors.fill: parent
                                variant: inputField.activeFocus ? "focus" : "pane"
                                radius: Styling.radius(16)
                                enableShadow: true

                                DropArea {
                                    anchors.fill: parent
                                    onDropped: drop => {
                                        if (drop.urls && drop.urls.length > 0) {
                                            for (let i = 0; i < drop.urls.length; i++)
                                                mainChatArea.addAttachmentFromFile(drop.urls[i]);
                                            drop.accepted = true;
                                            return;
                                        }
                                        if (drop.text && drop.text.length > 0) {
                                            mainChatArea.addAttachmentsFromUriList(drop.text);
                                            drop.accepted = true;
                                        }
                                    }
                                }

                                ColumnLayout {
                                    id: composerLayout
                                    anchors.fill: parent
                                    spacing: 6

                                    Flickable {
                                        id: attachmentPreview
                                        height: visible ? Math.min(contentHeight, 120) : 0
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 12
                                        Layout.rightMargin: 12
                                        Layout.topMargin: 8
                                        Layout.preferredHeight: height
                                        visible: mainChatArea.pendingAttachments.length > 0
                                        clip: true
                                        boundsBehavior: Flickable.StopAtBounds
                                        AssistantScrollHandler {}
                                        interactive: contentHeight > height

                                        contentWidth: width
                                        contentHeight: attachmentsFlow.height

                                        Flow {
                                            id: attachmentsFlow
                                            width: attachmentPreview.width
                                            spacing: 6

                                            Repeater {
                                                model: mainChatArea.pendingAttachments

                                                Item {
                                                    width: 48
                                                    height: 48

                                                    StyledRect {
                                                        anchors.fill: parent
                                                        variant: "surface"
                                                        radius: Styling.radius(6)

                                                        Image {
                                                            anchors.fill: parent
                                                            anchors.margins: 2
                                                            source: "data:" + modelData.mimeType + ";base64," + modelData.base64
                                                            fillMode: Image.PreserveAspectCrop
                                                            sourceSize.width: 48
                                                            sourceSize.height: 48
                                                        }
                                                    }

                                                    Button {
                                                        anchors.right: parent.right
                                                        anchors.top: parent.top
                                                        anchors.rightMargin: -4
                                                        anchors.topMargin: -4
                                                        width: 16
                                                        height: 16
                                                        flat: true
                                                        z: 1

                                                        contentItem: StyledText {
                                                            text: Icons.cancel
                                                            font.family: Icons.font
                                                            font.pixelSize: Styling.fontSize(-4)
                                                            color: Colors.overSurface
                                                            horizontalAlignment: Text.AlignHCenter
                                                            verticalAlignment: Text.AlignVCenter
                                                        }

                                                        background: Rectangle {
                                                            color: Colors.surfaceBright
                                                            radius: 8
                                                        }

                                                        onClicked: mainChatArea.removeAttachment(index)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    ScrollView {
                                        objectName: "assistantTypingArea"
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        Layout.leftMargin: 16
                                        Layout.rightMargin: 16
                                        Layout.topMargin: attachmentPreview.visible ? 0 : 8

                                        TextArea {
                                            id: inputField
                                            objectName: "assistantDraft"
                                            focus: true
                                            activeFocusOnTab: true
                                            cursorVisible: activeFocus && root.wantsFocus && root.windowFocused
                                            onActiveFocusChanged: {
                                                if (activeFocus) {
                                                    // Typing in a pane makes its chat the active tab.
                                                    if (Ai.activeSession !== mainChatArea.session)
                                                        Ai.selectSession(mainChatArea.session);
                                                    root.requestKeyboardFocus();
                                                    if (!text)
                                                        root.chooseRandomDweeboPrompt();
                                                }
                                            }
                                            // TextArea accepts the press before the background
                                            // MouseArea can request keyboard ownership.
                                            TapHandler {
                                                onPressedChanged: {
                                                    if (pressed) {
                                                        root.wantsFocus = true;
                                                        inputField.forceActiveFocus();
                                                    }
                                                }
                                            }
                                            placeholderText: mainChatArea.isWelcome ? "Ask AI or type /help..." : root.randomDweeboPrompt
                                            placeholderTextColor: Colors.outline
                                            font.pixelSize: Styling.fontSize(0)
                                            color: Colors.overBackground
                                            wrapMode: TextEdit.Wrap

                                            onTextChanged: {
                                                mainChatArea.session.inputDraft = text;
                                                mainChatArea.session.bridgeDirty = true;
                                                if (text.startsWith("/")) {
                                                    const query = text.substring(1).toLowerCase();
                                                    suggestionsModel.clear();
                                                    root.slashCommands.forEach(cmd => {
                                                        if (cmd.name.startsWith(query)) {
                                                            suggestionsModel.append(cmd);
                                                        }
                                                    });
                                                    if (suggestionsList.currentIndex < 0 || suggestionsList.currentIndex >= suggestionsModel.count)
                                                        suggestionsList.currentIndex = 0;
                                                } else {
                                                    suggestionsModel.clear();
                                                }
                                            }

                                            background: null

                                            Keys.priority: Keys.BeforeItem
                                            Keys.onShortcutOverride: event => {
                                                if (event.matches(StandardKey.Paste))
                                                    event.accepted = true;
                                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                                        && event.modifiers === Qt.NoModifier
                                                        && Object.keys(mainChatArea.session.pendingPermissions).length > 0)
                                                    event.accepted = true;
                                            }
                                            Keys.onPressed: event => {
                                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                                                        && event.modifiers === Qt.NoModifier
                                                        && !event.isAutoRepeat
                                                        && root.approvePendingCommand()) {
                                                    event.accepted = true;
                                                    return;
                                                }
                                                if (suggestionsPopup.visible) {
                                                    if (event.key === Qt.Key_Up) {
                                                        suggestionsPopup.selectPrevious();
                                                        event.accepted = true;
                                                        return;
                                                    } else if (event.key === Qt.Key_Down) {
                                                        suggestionsPopup.selectNext();
                                                        event.accepted = true;
                                                        return;
                                                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Tab) {
                                                        suggestionsPopup.executeSelection();
                                                        event.accepted = true;
                                                        return;
                                                    }
                                                }
                                                if (event.matches(StandardKey.Paste)) {
                                                    clipboardTypesProcess.running = true;
                                                    event.accepted = true;
                                                    return;
                                                }
                                                if (event.key === Qt.Key_Escape) {
                                                    if (root.menuExpanded) {
                                                        root.menuExpanded = false;
                                                    } else {
                                                        // Never cancel the agent with Escape — that left broken
                                                        // tool_call history and "No response" on the next message.
                                                        // Use the Stop button to abort; Escape only releases focus.
                                                        root.wantsFocus = false;
                                                        inputField.focus = false;
                                                    }
                                                    event.accepted = true;
                                                    return;
                                                }
                                                if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && !(event.modifiers & Qt.ShiftModifier)) {
                                                    if (text.trim().length > 0 || mainChatArea.pendingAttachments.length > 0) {
                                                        root.sendCurrentMessage();
                                                    }
                                                    event.accepted = true;
                                                }
                                            }
                                            Component.onCompleted: {
                                                if (root.active)
                                                    forceActiveFocus();
                                            }
                                        }
                                    }

                                    RowLayout {
                                        id: composerActions
                                        objectName: "assistantComposerActions"
                                        Layout.fillWidth: true
                                        Layout.leftMargin: 16
                                        Layout.rightMargin: 16
                                        Layout.bottomMargin: 8

                                        Button {
                                            id: autoApproveButton
                                            objectName: "assistantAutoApproveButton"
                                            Layout.preferredWidth: implicitWidth
                                            Layout.preferredHeight: 36
                                            implicitWidth: autoApproveContent.implicitWidth + 16
                                            padding: 8
                                            flat: true
                                            checkable: true
                                            checked: mainChatArea.session.autoApprove
                                            onClicked: {
                                                mainChatArea.session.autoApprove = !mainChatArea.session.autoApprove;
                                                root.requestKeyboardFocus();
                                                inputField.forceActiveFocus();
                                            }
                                            Accessible.name: "Auto approve tool requests for this chat"
                                            contentItem: RowLayout {
                                                id: autoApproveContent
                                                spacing: 8
                                                Rectangle {
                                                    Layout.preferredWidth: 28
                                                    Layout.preferredHeight: 16
                                                    radius: 8
                                                    color: Qt.alpha(Colors.primary, mainChatArea.session.autoApprove ? 0.18 : 0.04)
                                                    border.width: Config.controlBorderWidth
                                                    border.color: mainChatArea.session.autoApprove ? Colors.primary : Colors.outline
                                                    Rectangle {
                                                        width: 10
                                                        height: 10
                                                        radius: 5
                                                        anchors.verticalCenter: parent.verticalCenter
                                                        x: mainChatArea.session.autoApprove ? parent.width - width - 3 : 3
                                                        color: mainChatArea.session.autoApprove ? Colors.primary : Colors.outline
                                                        Behavior on x {
                                                            enabled: Config.animDuration > 0
                                                            NumberAnimation { duration: Config.animDuration / 2 }
                                                        }
                                                    }
                                                }
                                                StyledText {
                                                    text: "Auto approve"
                                                    font.pixelSize: Styling.fontSize(-1)
                                                    color: mainChatArea.session.autoApprove ? Colors.primary : Colors.overSurface
                                                }
                                            }
                                            background: Rectangle {
                                                radius: Styling.radius(8)
                                                color: Qt.alpha(Colors.primary, autoApproveButton.down ? 0.16 : autoApproveButton.hovered ? 0.08 : 0)
                                                border.width: autoApproveButton.visualFocus ? Config.controlBorderWidth : 0
                                                border.color: Colors.primary
                                            }
                                            StyledToolTip {
                                                show: autoApproveButton.hovered
                                                tooltipText: mainChatArea.session.autoApprove
                                                    ? "Auto approve is on for this chat · Click to turn off"
                                                    : "Auto approve is off · Click to approve tool requests in this chat"
                                            }
                                        }

                                        Button {
                                            Layout.preferredWidth: 96
                                            Layout.preferredHeight: 32
                                            flat: true

                                            contentItem: StyledText {
                                                text: "Add image"
                                                font.pixelSize: Styling.fontSize(0)
                                                color: Colors.outline
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }

                                            background: Rectangle {
                                                color: parent.hovered ? Colors.surfaceBright : "transparent"
                                                radius: 16
                                            }

                                            Accessible.name: "Add image"
                                            StyledToolTip {
                                                show: parent.hovered
                                                tooltipText: "Choose a picture, paste with Ctrl+V, or drop it here"
                                            }
                                            onClicked: zenityProcess.running = true
                                        }
                                        Item {
                                            Layout.fillWidth: true
                                        }

                                        Button {
                                            Layout.preferredWidth: 32
                                            Layout.preferredHeight: 32
                                            flat: true
                                            Accessible.name: "Send"
                                            visible: inputField.text.length > 0 || mainChatArea.pendingAttachments.length > 0
                                            enabled: !mainChatArea.session.waitingForCodexSignIn

                                            contentItem: StyledText {
                                                text: Icons.paperPlane
                                                font.family: Icons.font
                                                font.pixelSize: Styling.fontSize(6)
                                                color: Styling.srItem("overprimary")
                                                horizontalAlignment: Text.AlignHCenter
                                                verticalAlignment: Text.AlignVCenter
                                            }

                                            background: Rectangle {
                                                color: parent.hovered ? Colors.surfaceBright : "transparent"
                                                radius: 16
                                            }

                                            onClicked: {
                                                if (inputField.text.trim().length > 0 || mainChatArea.pendingAttachments.length > 0) {
                                                    root.sendCurrentMessage();
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Slash suggestions sit above the input (sibling of the input pane so
                            // they are not clipped by it). Not a Popup — avoids overlay ghost text.
                            StyledRect {
                                id: suggestionsPopup
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.top
                                anchors.bottomMargin: 8
                                height: visible ? Math.min(suggestionsModel.count * 40 + 8, mainChatArea.isWelcome ? 128 : 208) : 0
                                visible: inputField.text.startsWith("/") && suggestionsModel.count > 0
                                z: 20
                                variant: "popup"
                                radius: Config.roundness
                                enableShadow: false
                                clip: true

                                function selectNext() {
                                    if (suggestionsModel.count === 0)
                                        return;
                                    suggestionsList.currentIndex = (suggestionsList.currentIndex + 1) % suggestionsModel.count;
                                }

                                function selectPrevious() {
                                    if (suggestionsModel.count === 0)
                                        return;
                                    suggestionsList.currentIndex = (suggestionsList.currentIndex - 1 + suggestionsModel.count) % suggestionsModel.count;
                                }

                                function executeSelection() {
                                    if (suggestionsList.currentIndex >= 0 && suggestionsList.currentIndex < suggestionsModel.count) {
                                        let item = suggestionsModel.get(suggestionsList.currentIndex);
                                        inputField.text = "/" + item.name + " ";
                                        inputField.cursorPosition = inputField.text.length;
                                        inputField.forceActiveFocus();
                                    }
                                }

                                ListView {
                                    id: suggestionsList
                                    anchors.fill: parent
                                    anchors.margins: 4
                                    clip: true
                                    interactive: contentHeight > height
                                    currentIndex: 0

                                    model: ListModel {
                                        id: suggestionsModel
                                    }

                                    highlightMoveDuration: 0

                                    delegate: Button {
                                        id: suggestionDelegate
                                        width: suggestionsList.width
                                        height: 40
                                        flat: true
                                        highlighted: ListView.isCurrentItem

                                        contentItem: RowLayout {
                                            anchors.fill: parent
                                            anchors.leftMargin: 12
                                            anchors.rightMargin: 12
                                            spacing: 8

                                            StyledText {
                                                renderType: Text.NativeRendering
                                                font.hintingPreference: Font.PreferFullHinting
                                                text: "/" + model.name
                                                font.family: Config.theme.font
                                                font.weight: Font.Bold
                                                color: (suggestionDelegate.highlighted || suggestionDelegate.hovered)
                                                    ? Colors.primary
                                                    : Colors.overSurface
                                            }

                                            StyledText {
                                                renderType: Text.NativeRendering
                                                font.hintingPreference: Font.PreferFullHinting
                                                text: model.description
                                                font.family: Config.theme.font
                                                color: Colors.outline
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                            }
                                        }

                                        background: StyledRect {
                                            variant: (suggestionDelegate.highlighted || suggestionDelegate.hovered) ? "focus" : "transparent"
                                            radius: Math.max(0, Config.roundness)
                                        }

                                        onClicked: {
                                            suggestionsList.currentIndex = index;
                                            suggestionsPopup.executeSelection();
                                        }
                                    }
                                }
                            }
                        }

                    StyledText {
                        renderType: Text.NativeRendering
                        font.hintingPreference: Font.PreferFullHinting
                            anchors.top: inputContainer.bottom
                            anchors.topMargin: 8
                            anchors.horizontalCenter: inputContainer.horizontalCenter

                            text: mainChatArea.session.currentModel ? mainChatArea.session.currentModel.name : ""
                            color: Colors.outline
                            font.family: Config.theme.font
                            font.pixelSize: Styling.fontSize(-2)
                            font.weight: Font.Medium

                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -4
                                cursorShape: Qt.PointingHandCursor
                                onClicked: {
                                    modelSelector.agentSelection = false;
                                    modelSelector.open();
                                }
                            }

                            visible: mainChatArea.isWelcome

                            Behavior on opacity {
                                NumberAnimation {
                                    duration: 200
                                }
                            }

                            opacity: visible ? 1 : 0
                        }
                    }
                        }
                    }
                }
            }
        }

        Menu {
            id: backendMenu
            width: Math.min(320, sidebarContainer.width - 24)
            x: Math.max(12, Math.min(backendButton.mapToItem(sidebarContainer, 0, 0).x,
                sidebarContainer.width - width - 12))
            y: backendButton.mapToItem(sidebarContainer, 0, backendButton.height).y + 8
            padding: 8
            spacing: 4
            background: StyledRect {
                variant: "popup"
                radius: Config.roundness
                border.width: 1
                border.color: Qt.alpha(Colors.primary, 0.22)
            }

            MenuItem {
                id: choice_codex
                property string agentId: "codex"
                property string subtitle: "Your OpenAI account"
                property bool free: false
                readonly property bool selected: !Ai.activeSession.promptWriter && Ai.activeSession.currentAgentId === agentId
                text: "Codex"
                implicitHeight: 66
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_codex.selected ? "focus" : choice_codex.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_codex.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_codex.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_codex.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_codex.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_codex.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                }
                onTriggered: {
                    if (Ai.activeSession.promptWriter || Ai.activeSession.currentAgentId !== agentId || agentId.startsWith("free-") || agentId === "google") Ai.newSession(agentId);
                }
            }
            MenuItem {
                id: choice_claude
                property string agentId: "claude"
                property string subtitle: "Your Claude login · modes, skills and /commands"
                property bool free: false
                readonly property bool selected: !Ai.activeSession.promptWriter && Ai.activeSession.currentAgentId === agentId
                text: "Claude Code"
                implicitHeight: 66
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_claude.selected ? "focus" : choice_claude.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_claude.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_claude.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_claude.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_claude.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_claude.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                }
                onTriggered: {
                    if (Ai.activeSession.promptWriter || Ai.activeSession.currentAgentId !== agentId || agentId.startsWith("free-") || agentId === "google") Ai.newSession(agentId);
                }
            }
            MenuItem {
                id: choice_claude_opencode
                property string agentId: "claude-opencode"
                property var agentIds: ["claude-opencode", "codex-opencode"]
                property string subtitle: "Claude or Codex plans and reviews · OpenCode Go writes the code"
                property bool free: false
                readonly property bool selected: Ai.activeSession.currentAgentId === "claude-opencode" || Ai.activeSession.currentAgentId === "codex-opencode"
                text: "Planner + OpenCode"
                implicitHeight: 66
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_claude_opencode.selected ? "focus" : choice_claude_opencode.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_claude_opencode.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_claude_opencode.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_claude_opencode.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_claude_opencode.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_claude_opencode.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                }
                onTriggered: {
                    if (Ai.activeSession.currentAgentId !== "claude-opencode" && Ai.activeSession.currentAgentId !== "codex-opencode") Ai.newSession(agentId);
                }
            }
            MenuItem {
                id: choice_prompt_writer
                property string engine: StateService.get("lastPromptWriterEngine", "claude")
                property string subtitle: "Asks questions to turn your idea into a vivid prompt"
                property bool free: false
                readonly property bool selected: Ai.activeSession.promptWriter
                text: "Prompt Writer"
                implicitHeight: 88
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_prompt_writer.selected ? "focus" : choice_prompt_writer.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_prompt_writer.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_prompt_writer.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_prompt_writer.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_prompt_writer.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_prompt_writer.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                    RowLayout {
                        spacing: 6
                        Repeater {
                            model: [{id: "claude", label: "Claude"}, {id: "deepseek", label: "DeepSeek"}, {id: "codex", label: "OpenAI"}]
                            delegate: StyledRect {
                                required property var modelData
                                implicitWidth: chipLabel.implicitWidth + 16
                                implicitHeight: chipLabel.implicitHeight + 6
                                radius: Math.max(0, Config.roundness)
                                variant: (choice_prompt_writer.selected ? Ai.activeSession.currentAgentId === modelData.id : choice_prompt_writer.engine === modelData.id) ? "focus" : "common"
                                Accessible.name: "Prompt Writer on " + modelData.label
                                StyledText {
                                    id: chipLabel
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: Colors.overSurface
                                    font.pixelSize: Styling.fontSize(-4)
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        choice_prompt_writer.engine = modelData.id;
                                        choice_prompt_writer.triggered();
                                    }
                                }
                            }
                        }
                    }
                }
                onTriggered: {
                    StateService.set("lastPromptWriterEngine", engine);
                    if (!Ai.activeSession.promptWriter || Ai.activeSession.currentAgentId !== engine) Ai.newSession(engine, true);
                }
            }
            MenuItem {
                id: choice_opencode
                property string agentId: "opencode"
                property string subtitle: "OpenCode Go open models plan and review · OpenCode modes write the code"
                property bool free: false
                readonly property bool selected: Ai.activeSession.currentAgentId === agentId
                text: "OpenCode"
                implicitHeight: 66
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_opencode.selected ? "focus" : choice_opencode.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_opencode.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_opencode.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_opencode.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_opencode.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_opencode.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                }
                onTriggered: {
                    if (Ai.activeSession.currentAgentId !== agentId || agentId.startsWith("free-") || agentId === "google") Ai.newSession(agentId);
                }
            }
            MenuItem {
                id: choice_google
                property string agentId: "google"
                property string subtitle: "Gemini Flash Lite · Google API key"
                property bool free: false
                readonly property bool selected: Ai.activeSession.currentAgentId === agentId
                text: "Google Gemini"
                implicitHeight: 66
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_google.selected ? "focus" : choice_google.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_google.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_google.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_google.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_google.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_google.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                }
                onTriggered: {
                    if (Ai.activeSession.currentAgentId !== agentId || agentId.startsWith("free-") || agentId === "google") Ai.newSession(agentId);
                }
            }
            MenuItem {
                id: choice_deepseek
                property string agentId: "deepseek"
                property string subtitle: "DeepSeek V4 Flash / Pro · DeepSeek API key"
                property bool free: false
                readonly property bool selected: !Ai.activeSession.promptWriter && Ai.activeSession.currentAgentId === agentId
                text: "DeepSeek"
                implicitHeight: 66
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_deepseek.selected ? "focus" : choice_deepseek.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_deepseek.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_deepseek.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_deepseek.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_deepseek.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_deepseek.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                }
                onTriggered: {
                    if (Ai.activeSession.promptWriter || Ai.activeSession.currentAgentId !== agentId || agentId.startsWith("free-") || agentId === "google" || agentId === "deepseek") Ai.newSession(agentId);
                }
            }
            MenuItem {
                id: choice_ollama
                property string agentId: "ollama"
                property string subtitle: "Local Ollama models · no API key needed"
                property bool free: false
                readonly property bool selected: Ai.activeSession.currentAgentId === agentId
                text: "Ollama Local"
                implicitHeight: 66
                padding: 12
                Accessible.name: text + (free ? ", free" : "") + (selected ? ", selected" : "")
                background: StyledRect {
                    variant: choice_ollama.selected ? "focus" : choice_ollama.highlighted ? "common" : "transparent"
                    radius: Math.max(0, Config.roundness)
                    border.width: choice_ollama.selected ? Config.controlBorderWidth : 0
                    border.color: Qt.alpha(Colors.primary, 0.3)
                }
                contentItem: ColumnLayout {
                    spacing: 4
                    RowLayout {
                        spacing: 8
                        StyledText {
                            Layout.fillWidth: true
                            text: choice_ollama.text
                            color: Colors.overSurface
                            font.pixelSize: Styling.fontSize(-1)
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        StyledText {
                            visible: choice_ollama.free
                            text: "FREE"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(-4)
                            font.weight: Font.DemiBold
                        }
                        StyledText {
                            visible: choice_ollama.selected
                            text: "✓"
                            color: Colors.primary
                            font.pixelSize: Styling.fontSize(0)
                        }
                    }
                    StyledText {
                        Layout.fillWidth: true
                        text: choice_ollama.subtitle
                        color: Colors.outline
                        font.pixelSize: Styling.fontSize(-3)
                        elide: Text.ElideRight
                    }
                }
                onTriggered: {
                    if (Ai.activeSession.currentAgentId !== agentId || agentId.startsWith("free-") || agentId === "google" || agentId === "deepseek" || agentId === "ollama") Ai.newSession(agentId);
                }
            }
        }
    }
}
