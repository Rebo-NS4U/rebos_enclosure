//@ pragma UseQApplication
//@ pragma ShellId rebos-assistant-ui
//@ pragma DataDir $BASE/rebos_shell
//@ pragma StateDir $BASE/rebos-assistant
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Wayland._BackgroundEffect
import qs.config
import qs.modules.services
import qs.modules.globals
import qs.modules.sidebar
import qs.modules.components
ShellRoot {
    // The launcher starts this UI on demand. Keep it while any task needs it;
    // parked bridges retain drafts/history while the hidden UI releases RAM.
    Timer {
        interval: 60000
        running: Ai.sessionsReady && !GlobalStates.assistantVisible
            && !ReaderMeaning.busy && Ai.sessions.every(session => session.agentParked || !session.sessionEnabled)
        onTriggered: {
            for (let session of Ai.sessions) session.checkpointBridge();
            idleExit.start();
        }
    }
    Timer { id: idleExit; interval: 250; onTriggered: {
        if (!GlobalStates.assistantVisible
            && !ReaderMeaning.busy && Ai.sessions.every(session => session.agentParked || !session.sessionEnabled)) Qt.quit();
    } }
    IpcHandler {
        target: "assistant"
        function toggle(): void { GlobalStates.toggleAssistant(); }
        function dismiss(): void { GlobalStates.hideAssistant(); }
        function reveal(): void {
            if (!GlobalStates.assistantVisible) GlobalStates.toggleAssistant();
            else GlobalStates.assistantFocusRequested(true);
        }
        function readerMeaningStart(payload: string): string {
            try { return ReaderMeaning.start(JSON.parse(payload)); }
            catch (error) { return JSON.stringify({error: "Invalid passage lookup."}); }
        }
        function readerMeaningStatus(token: string): string { return ReaderMeaning.status(token); }
        function readerMeaningCancel(token: string): string { ReaderMeaning.cancel(token); return "{}"; }
        function status(): string {
            return JSON.stringify({visible: GlobalStates.assistantVisible, sessions: Ai.sessions.length, parked: Ai.sessions.filter(session => session.agentParked).length, busySessions: Ai.sessions.filter(session => session.isBusy).length, ready: Ai.sessionsReady, channel: Ai.activeSession.channelId, agent: Ai.activeSession.currentAgentId, model: Ai.activeSession.currentSessionModelId, connected: Ai.activeSession.sessionReady, connectionStatus: Ai.activeSession.statusText, lastError: Ai.activeSession.lastError, busy: Ai.activeSession.isBusy, activityStatus: Ai.activeSession.activityStatus, screen: GlobalStates.assistantScreenName, available: GlobalStates.assistantAvailable, pinned: GlobalStates.assistantPinned, width: GlobalStates.assistantWidth});
        }
        function repairFreeConnections(): string {
            let repaired = [];
            for (let session of Ai.sessions) {
                if ((!session.currentAgentId.startsWith("free-") && session.currentAgentId !== "deepseek") || session.isBusy
                    || session.questionRequests.length || Object.keys(session.pendingPermissions).length) continue;
                if (!/This chat uses (dweebo_openrouter|dweebo_deepseek), but your current provider is openai/.test(session.agentStderrTail)) continue;
                session.reconnectAgent();
                repaired.push(session.channelId);
            }
            return JSON.stringify({reconnected: repaired});
        }
        function focusChannel(channel: string): bool {
            let session = Ai.sessions.find(item => item.channelId === channel);
            if (!session) return false;
            Ai.selectSession(session);
            if (!GlobalStates.assistantVisible) GlobalStates.toggleAssistant();
            return true;
        }
        function backendErrors(): string {
            return JSON.stringify(Ai.sessions.filter(session => (session.currentAgentId.startsWith("free-") || session.currentAgentId === "google" || session.currentAgentId === "deepseek" || session.currentAgentId === "ollama" || session.currentAgentId === "opencode" || session.isClaude)).map(session => ({
                channel: session.channelId, agent: session.currentAgentId, error: session.lastError,
                connected: session.sessionReady, busy: session.isBusy,
                pendingMethods: Object.values(session.pendingRpc).map(request => request.method),
                permissions: Object.keys(session.pendingPermissions).length, questions: session.questionRequests.length,
                stderr: session.agentStderrTail.replace(/(?:sk-[A-Za-z0-9_-]+|AIza[A-Za-z0-9_-]+)/g, "[redacted]")
            })));
        }
        function releaseIdle(): string {
            let released = 0;
            for (let session of Ai.sessions) {
                if (session.releaseIdleAgent()) released++;
            }
            return JSON.stringify({released: released});
        }
    }
    Component.onCompleted: { let ready = Ai.models; }
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: panel
            required property ShellScreen modelData
            screen: modelData
            // Map only while open; the sidebar appears at its final position.
            visible: !GlobalStates.assistantPinned && sidebar.presented
            anchors { top: true; bottom: true; left: true; right: true }
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.namespace: "rebos-assistant"
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.keyboardFocus: sidebar.active && sidebar.wantsFocus && !GlobalStates.assistantPinned ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
            mask: Region {
                regions: [
                    Region { item: !GlobalStates.assistantPinned && (sidebar.active || sidebar.hitbox.visible) ? sidebar.hitbox : null },
                    Region { item: !GlobalStates.assistantPinned && sidebar.active ? sidebar.resizeHitbox : null }
                ]
            }
            BackgroundEffect.blurRegion: Region {
                regions: [
                    // A nonempty off-screen region prevents an empty blur mask
                    // from being interpreted as full-screen blur at either endpoint.
                    Region { x: -2; y: -2; width: 1; height: 1 },
                    BlurRegion { target: GlobalStates.assistantPinned ? null : sidebar.blurTarget }
                ]
            }
            AssistantWindow { id: tiledWindow; targetScreen: panel.modelData }
            AssistantSidebar {
                id: sidebar
                targetScreen: panel.modelData
                tiled: GlobalStates.assistantPinned
                windowFocused: !tiled || tiledWindow.compositorFocused
                parent: tiled ? tiledWindow.contentItem : panel.contentItem
                anchors.topMargin: !tiled && Config.bar.position === "top" ? (Config.bar.style === "island" ? 36 : 52) : 0
                anchors.bottomMargin: !tiled && Config.bar.position === "bottom" ? (Config.bar.style === "island" ? 36 : 52) : 0
            }
        }
    }
}
