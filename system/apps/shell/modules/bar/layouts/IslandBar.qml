pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Widgets
import Quickshell.Wayland._BackgroundEffect
import qs.config
import qs.modules.bar.clock
import qs.modules.bar.systray
import qs.modules.bar.audioformat
import qs.modules.bar.workspaces
import qs.modules.components
import qs.modules.services
import qs.modules.globals
import qs.modules.theme
import qs.modules.widgets.launcher
import "../island"
import ".."
import "../../.." as ShellWidgets

Item {
    id: root

    anchors.fill: parent
    required property ShellScreen screen
    focus: true

    Component.onCompleted: {
        Visibilities.registerIsland(root.screen.name, root);
    }

    Component.onDestruction: {
        Visibilities.unregisterIsland(root.screen.name, root);
    }

    readonly property int islandHeight: Styling.spacing(BarAppearance.instrument ? 40 : 36)
    readonly property int triggerHeight: 8
    readonly property real cornerRadius: Styling.radius(4)

    // Current morphing state: "collapsed" | "notification" | "osd" | "dashboard" | "devices" | "wifi" | "apps" | "projects"
    property string currentMode: "collapsed"
    property string previousMode: "collapsed"
    // Keep outgoing loaders alive independently of their animated opacity.
    property var fadingModes: []
    Timer {
        id: fadeCleanup
        interval: root.contentFadeOutDuration + 32
        onTriggered: root.fadingModes = []
    }
    Connections {
        target: Motion
        function onEnabledChanged() {
            if (!Motion.enabled) {
                fadeCleanup.stop();
                root.fadingModes = [];
                revealAnimation.stop();
                root.revealProgress = Qt.binding(() => root.isExpanded ? 1 : 0);
            }
        }
    }
    property real revealProgress: isExpanded ? 1 : 0
    Behavior on revealProgress {
        enabled: Motion.enabled
        NumberAnimation {
            id: revealAnimation
            duration: root.isExpanded ? root.morphDuration : root.morphCollapseDuration
            easing.type: Easing.InOutCubic
        }
    }

    property bool openedFromHidden: false
    property bool retractingToHidden: false
    readonly property bool isExpanded: currentMode !== "collapsed" && !retractingToHidden
    readonly property bool islandActive: isExpanded && currentMode !== "notification" && currentMode !== "osd"

    function finishRetraction() {
        if (root.retractingToHidden) {
            slideUpAnim.stop();
            retractFinishTimer.stop();
            barHoverAnim.stop();
            root.openedFromHidden = false;
            root.currentMode = "collapsed";
            root.retractingToHidden = false;
            root.containerY = -root.islandHeight;
        }
    }

    function closePopupsForTransition(from, to) {
        // Passive alerts must not dismiss notes belonging to a pinned reader.
        const passive = ["collapsed", "notification", "osd"];
        if (passive.indexOf(from) >= 0 && passive.indexOf(to) >= 0) return;
        FocusGrabManager.clearTopGrab();
        Visibilities.closeActiveBarPopup();
    }

    function collapse() {
        if (root.currentMode === "collapsed" && !root.retractingToHidden && Visibilities.currentActiveModule === "")
            return;

        islandOsdTimer.stop();
        root.debounceActive = false;
        exitDebounceTimer.stop();
        if (slideDownAnim.running)
            slideDownAnim.stop();
        if (barHoverAnim.running)
            barHoverAnim.stop();

        GlobalStates.clearLauncherState();
        GlobalStates.clearProjectPickerState();
        if (Visibilities.currentActiveModule !== "") {
            Visibilities.currentActiveModule = "";
        }
        closePopupsForTransition(root.currentMode, "collapsed");

        if (root.openedFromHidden && !root.barAlwaysVisible && root.currentMode !== "collapsed") {
            root.retractingToHidden = true;
            GlobalStates.islandOpen = false;
            GlobalStates.islandLauncherOpen = false;
            retractFinishTimer.restart();
            slideUpAnim.stop();
            slideUpAnim.from = root.containerY;
            slideUpAnim.to = -root.targetHeight;
            slideUpAnim.start();
            return;
        }

        root.retractingToHidden = false;
        retractFinishTimer.stop();
        slideUpAnim.stop();
        root.openedFromHidden = false;
        root.currentMode = "collapsed";
        root.containerY = root.shouldBeRevealed ? 0 : -root.islandHeight;
    }

    readonly property alias typingPractice: typingView
    readonly property bool typingDialogActive: typingView.filePickerActive
    readonly property bool typingFullscreen: currentMode === "typing" && typingView.fullscreen
    function expand(mode: string) {
        if (mode === "typing" && typingView.pinned) {
            for (const client of NiriService.clients.values) {
                if (client.title === readerWindow.title) { NiriService.focusWindow(client.id); break; }
            }
            return;
        }
        if (mode === "sound" || mode === "mic" || mode === "battery")
            mode = "devices";
        closePopupsForTransition(root.currentMode, mode || "dashboard");
        if (root.retractingToHidden) {
            root.retractingToHidden = false;
            retractFinishTimer.stop();
            slideUpAnim.stop();
        }
        if (barHoverAnim.running)
            barHoverAnim.stop();
        if (slideDownAnim.running)
            slideDownAnim.stop();

        const wasHidden = !root.barNormallyVisible && root.currentMode === "collapsed";
        if (root.currentMode === "collapsed") {
            root.openedFromHidden = !root.barNormallyVisible;
        }
        if (root.currentMode !== mode) {
            root.previousMode = root.currentMode;
        }
        root.currentMode = mode || "dashboard";
        if (root.currentMode === "typing") Qt.callLater(() => { if (root.currentMode === "typing") typingView.reopen(); });
        if (wasHidden && !root.islandActive) {
            slideDownAnim.from = -root.targetHeight;
            slideDownAnim.to = 0;
            slideDownAnim.start();
        } else {
            root.containerY = 0;
        }
        if (root.currentMode === "dashboard") {
            NetworkService.update();
            BluetoothService.updateStatus();
        }
    }

    function isWindowTouchingTop(win): bool {
        if (!win)
            return false;
        if (win.floating) {
            const y = (win.at && win.at.length > 1) ? Number(win.at[1]) : 0;
            const h = (win.size && win.size.length > 1) ? Number(win.size[1]) : 0;
            return (y + h > 0) && (y <= (root.islandHeight + 8));
        }
        // Tiled windows in Niri attach to the top of the workspace view
        return true;
    }

    readonly property var activeWorkspace: {
        const list = NiriService.workspaces.values;
        if (list && list.length > 0) {
            for (let i = 0; i < list.length; i++) {
                const ws = list[i];
                if (ws && (ws.output === root.screen.name || (!ws.output && Quickshell.screens.length <= 1)) && ws.active)
                    return ws;
            }
        }
        if (NiriService.focusedWorkspace && (NiriService.focusedWorkspace.output === root.screen.name || Quickshell.screens.length <= 1))
            return NiriService.focusedWorkspace;
        return null;
    }

    readonly property int activeWorkspaceWindows: {
        if (!activeWorkspace)
            return 0;
        return NiriService.windowsForWorkspace(activeWorkspace.id).length;
    }
    readonly property bool hasActiveWindows: activeWorkspaceWindows > 0
    readonly property bool hasWindowTouchingTop: {
        const ws = root.activeWorkspace;
        if (ws) {
            const windows = NiriService.windowsForWorkspace(ws.id);
            if (windows && windows.length > 0) {
                for (let i = 0; i < windows.length; i++) {
                    if (isWindowTouchingTop(windows[i]))
                        return true;
                }
                return false;
            }
        }
        if (root.screenFocusedClient && isWindowTouchingTop(root.screenFocusedClient))
            return true;
        return false;
    }
    readonly property bool hasNotifications: !Notifications.silent && Notifications.popupList && Notifications.popupList.length > 0

    onHasNotificationsChanged: {
        if (hasNotifications) {
            if (root.currentMode === "collapsed" || root.retractingToHidden) {
                root.expand("notification");
            }
        } else {
            if (root.currentMode === "notification") {
                root.collapse();
            }
        }
    }

    property string formattedTime: ""

    Timer {
        id: clockTimer
        interval: 1000
        running: !SuspendManager.isSuspending
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            const now = new Date();
            const format = Config.bar?.use12hFormat ? "hh:mm AP" : "HH:mm";
            root.formattedTime = Qt.formatTime(now, format);
        }
    }

    readonly property string batteryIcon: {
        let _ = Battery.percentage;
        let __ = Battery.isPluggedIn;
        let ___ = Battery.chargeState;
        return Battery.getBatteryIcon();
    }
    readonly property color batteryColor: {
        let _ = Battery.percentage;
        let __ = Battery.isPluggedIn;
        return BarAppearance.batteryStatusColor(Battery.percentage, Battery.isCharging);
    }

    readonly property bool audioMuted: Audio.sink?.audio?.muted ?? false
    readonly property real audioVolume: Audio.sink?.audio?.volume ?? 0.0

    readonly property int alertsCount: {
        if (Notifications.silent) return 0;
        let count = 0;
        const list = Notifications.appNameList;
        if (!list) return 0;
        for (let i = 0; i < list.length; i++) {
            const grp = Notifications.groupsByAppName[list[i]];
            if (grp?.notifications)
                count += grp.notifications.length;
        }
        return count;
    }

    readonly property var screenFocusedClient: {
        if (NiriService.focusedClient && (NiriService.focusedClient.output === root.screen.name || NiriService.focusedClient.monitor === root.screen.name))
            return NiriService.focusedClient;
        if (root.activeWorkspace && root.activeWorkspace.activeWindowId !== null) {
            const list = NiriService.clients.values;
            if (list) {
                const found = list.find(c => Number(c.id) === Number(root.activeWorkspace.activeWindowId));
                if (found) return found;
            }
        }
        return null;
    }

    readonly property bool lyricsInBar: !Config.bar.nebulaLayout && LyricsService.stripEnabled && MprisController.trackTitle !== ""

    readonly property bool isMediaPlaying: MprisController.isPlaying && MprisController.activePlayer !== null

    readonly property string contextLabel: {
        if (root.isMediaPlaying) {
            return MprisController.trackTitle || "Playing";
        }
        return root.screenFocusedClient?.title || "Desktop";
    }

    readonly property bool isHovered: nebulaHover.hovered || triggerHoverHandler.hovered || (islandHoverHandler.hovered && root.currentMode === "collapsed" && !root.retractingToHidden)
    property bool debounceActive: false
    readonly property bool isPinned: Config.bar?.pinned ?? false
    readonly property bool fullscreenOnScreen: NiriService.fullscreenOutputs.indexOf(root.screen.name) !== -1

    readonly property bool barAlwaysVisible: !fullscreenOnScreen && !NiriService.overviewOpen && (root.isPinned || !hasWindowTouchingTop)
    readonly property bool barNormallyVisible: !fullscreenOnScreen && (barAlwaysVisible || isHovered || debounceActive)

    readonly property bool shouldBeRevealed: {
        if (root.retractingToHidden)
            return false;
        if (currentMode === "osd")
            return true;
        if (root.isExpanded)
            return true;
        return barNormallyVisible;
    }

    readonly property int targetY: shouldBeRevealed ? 0 : -targetHeight
    readonly property bool isFullyRetracted: !shouldBeRevealed && (islandContainer.y <= -targetHeight + 1.0)
    readonly property bool hitboxExpanded: root.isExpanded || shouldBeRevealed || !isFullyRetracted

    property real containerY: shouldBeRevealed ? 0 : -islandHeight

    NumberAnimation {
        id: slideDownAnim
        target: root
        property: "containerY"
        duration: root.morphDuration
        easing.type: Motion.enterCurve
    }

    NumberAnimation {
        id: slideUpAnim
        target: root
        property: "containerY"
        duration: root.morphCollapseDuration
        easing.type: Motion.exitCurve
        onFinished: {
            root.finishRetraction();
        }
    }

    NumberAnimation {
        id: barHoverAnim
        target: root
        property: "containerY"
        duration: root.shouldBeRevealed ? root.morphDuration : root.morphCollapseDuration
        easing.type: root.shouldBeRevealed ? Motion.enterCurve : Motion.exitCurve
    }

    onShouldBeRevealedChanged: {
        if (root.isExpanded || root.retractingToHidden)
            return;
        barHoverAnim.stop();
        barHoverAnim.from = root.containerY;
        barHoverAnim.to = root.shouldBeRevealed ? 0 : -root.islandHeight;
        barHoverAnim.start();
    }

    readonly property int morphDuration: Math.round(Motion.base * 1.15)
    readonly property int morphCollapseDuration: Math.round(Motion.base * 0.95)
    readonly property int contentFadeInDuration: Math.round(Motion.enter * 0.85)
    readonly property int contentFadeOutDuration: Math.round(Motion.enter * 0.55)

    readonly property real typingScale: Math.max(0.8, Math.min(1.5, root.width / 1920))
    readonly property int typingCompactWidth: Math.max(1, Math.min(640 * typingScale, root.width - 32))
    readonly property int typingFullscreenWidth: Math.max(1, Math.min(960 * typingScale, root.width - 32))

    readonly property int targetWidth: {
        if (root.isExpanded || root.retractingToHidden) {
            let preferredWidth;
            switch (root.currentMode) {
            case "typing":
                return root.typingFullscreen ? root.typingFullscreenWidth : root.typingCompactWidth;
            case "osd":
                preferredWidth = 270;
                break;
            case "dashboard":
                preferredWidth = dashboardView.implicitWidth;
                break;
            case "apps":
            case "projects":
                preferredWidth = launcherView.implicitWidth + 16;
                break;
            case "devices":
                preferredWidth = deviceMenu.item?.implicitWidth ?? Styling.spacing(920);
                break;
            case "stats":
                preferredWidth = Styling.spacing(600);
                break;
            case "notification":
                preferredWidth = Styling.spacing(420);
                break;
            default:
                preferredWidth = root.detailPanels[root.currentMode]?.item?.implicitWidth ?? Styling.spacing(440);
            }
            return Math.max(1, Math.min(preferredWidth, root.width - 32));
        }
        if (root.lyricsInBar) return Math.max(1, root.width - 8);
        return Math.max(1, Math.min(collapsedView.naturalWidth, root.width - 32));
    }

    readonly property var detailPanels: ({
        devices: deviceMenu,
        wifi: wifiView,
        bluetooth: bluetoothView,
        alerts: alertsView,
        wallpapers: wallpapersView,
        weather: weatherView,
        media: mediaCenterView,
        calendar: calendarView
    })

    readonly property int menuHeightLimit: Math.max(1, root.height - 32)
    readonly property int wifiHeight: Math.min(Styling.spacing(360), menuHeightLimit)

    readonly property int targetHeight: {
        switch (root.currentMode) {
        case "osd":
            return osdView.implicitHeight;
        case "notification":
            return notificationView.implicitHeight || root.islandHeight;
        case "typing":
            return root.typingFullscreen ? root.height : Math.min(typingView.implicitHeight, menuHeightLimit);
        case "dashboard":
            return dashboardView.height;
        case "stats":
            return statsView.height;
        case "apps":
        case "projects":
            return launcherViewWrapper.height;
        default:
            return root.detailPanels[root.currentMode]?.height ?? root.islandHeight;
        }
    }

    onCurrentModeChanged: {
        if (Motion.enabled && root.previousMode !== "collapsed" && root.previousMode !== root.currentMode) {
            root.fadingModes = root.fadingModes.filter(mode => mode !== root.previousMode).concat([root.previousMode]);
            fadeCleanup.restart();
        }
        closePopupsForTransition(root.previousMode, root.currentMode);
        GlobalStates.islandOpen = (currentMode !== "collapsed" && currentMode !== "notification" && currentMode !== "osd" && !root.retractingToHidden);
        GlobalStates.islandLauncherOpen = ((currentMode === "apps" || currentMode === "projects") && !root.retractingToHidden);

        if (root.previousMode === "collapsed" && root.currentMode !== "collapsed") {
            root.openedFromHidden = !root.barAlwaysVisible;
        }
        root.previousMode = root.currentMode;

        if (currentMode === "apps" || currentMode === "projects") {
            GlobalStates.launcherMode = currentMode;
            Qt.callLater(() => {
                launcherView.forceActiveFocus();
                launcherView.focusSearchInput();
            });
        } else if (currentMode !== "collapsed" && currentMode !== "notification" && currentMode !== "osd") {
            Qt.callLater(() => {
                root.forceActiveFocus();
            });
        } else if (currentMode === "collapsed" && root.hasNotifications) {
            Qt.callLater(() => {
                if (root.currentMode === "collapsed" && root.hasNotifications) {
                    root.openedFromHidden = !root.barAlwaysVisible;
                    root.currentMode = "notification";
                }
            });
        }
    }

    Connections {
        target: GlobalStates
        function onLauncherModeChanged() {
            if (root.currentMode === "apps" || root.currentMode === "projects") {
                root.currentMode = GlobalStates.launcherMode;
            }
        }
    }

    Connections {
        target: Notifications
        function onSilentChanged() {
            if (Notifications.silent && root.currentMode === "notification") {
                root.collapse();
            }
        }
    }

    // OSD Morphing State & Connections
    property string osdIndicator: "volume"
    property real osdValue: 0.0
    property bool osdMuted: false

    Timer {
        id: islandOsdTimer
        interval: 2200
        repeat: false
        onTriggered: {
            if (root.currentMode === "osd") {
                root.collapse();
            }
        }
    }

    Timer {
        id: retractFinishTimer
        interval: root.morphCollapseDuration + 60
        repeat: false
        onTriggered: {
            root.finishRetraction();
        }
    }

    function triggerOsd(indicator: string, value: real, muted: bool) {
        // Keep the controls under the pointer while scrolling volume/brightness.
        if (root.currentMode === "collapsed" && root.isHovered)
            return;
        root.osdIndicator = indicator;
        root.osdValue = value;
        root.osdMuted = muted;
        if (root.currentMode === "collapsed" || root.currentMode === "osd") {
            root.expand("osd");
            islandOsdTimer.restart();
        }
    }

    Connections {
        target: Audio
        function onVolumeChanged(volume, muted, node) {
            root.triggerOsd("volume", volume, muted);
        }
        function onMicVolumeChanged(volume, muted, node) {
            root.triggerOsd("mic", volume, muted);
        }
    }

    Connections {
        target: Brightness
        function onBrightnessChanged(value, screen) {
            if (!screen || !root.screen || screen.name === root.screen.name || Brightness.syncBrightness) {
                root.triggerOsd("brightness", value, false);
            }
        }
    }

    // Contract properties for BarContent & UnifiedShellPanel
    readonly property int barTargetHeight: islandHeight
    readonly property int baseOuterMargin: 0
    readonly property int totalBarHeight: islandHeight
    readonly property bool timerInputActive: false
    readonly property bool dashboardInputActive: islandActive && currentMode === "dashboard"

    BlurRegion { id: islandBodyBlur; target: islandBody }
    readonly property Region backgroundBlur: Region {
        regions: [islandBodyBlur, lyricsStrip.backgroundBlur]
    }

    readonly property bool nebulaCollapsed: Config.bar.nebulaLayout && currentMode === "collapsed" && !retractingToHidden
    readonly property Item barHitbox: nebula.visible ? nebula.item.centerIsland : activeBarHitbox
    readonly property Item leftHitbox: nebula.visible ? nebula.item.leftIsland : null
    readonly property Item rightHitbox: nebula.visible ? nebula.item.rightIsland : null
    Loader {
        id: nebula
        active: Config.bar.nebulaLayout
        visible: item !== null && root.nebulaCollapsed && root.shouldBeRevealed
        width: root.width
        height: root.islandHeight - 4
        y: 4
        HoverHandler { id: nebulaHover }
        sourceComponent: NebulaBar {
            outputName: root.screen.name
            onOpenPanel: mode => root.expand(mode)
        }
    }

    // Stable dummy item for dashboardHitbox contract
    Item {
        id: dummyDashboardHitbox
        width: 0
        height: 0
        visible: false
    }
    readonly property Item dashboardHitbox: dummyDashboardHitbox

    Timer {
        id: exitDebounceTimer
        interval: 200
        repeat: false
        onTriggered: {
            root.debounceActive = false;
        }
    }

    onIsHoveredChanged: {
        if (isHovered) {
            exitDebounceTimer.stop();
            root.debounceActive = false;
        } else if (root.hasWindowTouchingTop && !root.isExpanded && !root.isPinned && !root.retractingToHidden) {
            root.debounceActive = true;
            exitDebounceTimer.restart();
        }
    }

    // Keyboard handling when expanded
    Keys.onPressed: event => {
        if (root.retractingToHidden) {
            event.accepted = true;
            return;
        }
        if (event.key === Qt.Key_Escape) {
            if (Visibilities.activeBarPopup && Visibilities.activeBarPopup.isOpen) {
                Visibilities.closeActiveBarPopup();
                event.accepted = true;
                return;
            }
            if (root.currentMode === "apps" || root.currentMode === "projects") {
                root.collapse();
            } else if (root.currentMode === "notification") {
                notificationView.dismissCurrent();
            } else if (root.currentMode !== "dashboard" && root.currentMode !== "collapsed") {
                root.expand("dashboard");
            } else {
                root.collapse();
            }
            event.accepted = true;
        }
    }

    // Wayland input mask hitbox
    Item {
        id: activeBarHitbox
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(0, islandContainer.y)
        width: root.isFullyRetracted ? triggerStrip.width : islandContainer.width
        height: root.fullscreenOnScreen && !root.isExpanded ? 0 : Math.max(root.triggerHeight, islandContainer.y + islandContainer.height - y)
    }

    // Slim top-edge trigger hitbox along upper bezel
    Item {
        id: triggerStrip
        anchors.horizontalCenter: parent.horizontalCenter
        y: 0
        width: Math.min(root.width, collapsedView.naturalWidth)
        height: root.triggerHeight

        HoverHandler {
            id: triggerHoverHandler
            enabled: !root.fullscreenOnScreen && root.currentMode === "collapsed" && !root.retractingToHidden
        }
    }

    readonly property Item lyricsPreviousHitbox: lyricsStrip.previousHitbox
    readonly property Item lyricsCalibrationButtonHitbox: lyricsStrip.calibrationButtonHitbox
    readonly property Item lyricsCalibrationHitbox: lyricsStrip.calibrationHitbox
    readonly property Item lyricsNextHitbox: lyricsStrip.nextHitbox
    BarLyrics {
        id: lyricsStrip
        // Keep the music wings independent of the center panel's morph.
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(0, root.width - 8)
        height: root.islandHeight
        y: Math.min(0, islandContainer.y)
        z: 1
        inlineMode: root.currentMode === "collapsed"
        splitAroundCenter: true
        property real centerWidth: root.isExpanded || root.retractingToHidden
            ? root.targetWidth : collapsedView.width
        Behavior on centerWidth {
            enabled: Motion.enabled
            NumberAnimation { duration: root.isExpanded ? root.morphDuration : root.morphCollapseDuration; easing.type: Easing.InOutCubic }
        }
        islandLeft: (width - centerWidth) / 2
        islandRight: (width + centerWidth) / 2
        calibrationParent: root
        onOpenMedia: root.expand("media")
        stripHeight: root.islandHeight
        available: root.lyricsInBar && root.shouldBeRevealed
            && !root.fullscreenOnScreen && !NiriService.overviewOpen
            && !GlobalStates.lockscreenVisible
    }

    // Quiet boundaries between the lyric wings and central controls.
    Repeater {
        model: 2
        delegate: Rectangle {
            required property int index
            objectName: "bar-lyrics-divider-" + index
            parent: islandContainer
            z: 2
            x: index === 0 ? collapsedView.x - 6 : collapsedView.x + collapsedView.width + 5
            y: (root.islandHeight - height) / 2
            width: 1
            height: Styling.fontSize(0)
            radius: 0.5
            color: Qt.alpha(BarAppearance.foregroundColor, 0.28)
            opacity: root.lyricsInBar ? collapsedView.opacity : 0
            visible: opacity > 0 && lyricsStrip.visible
        }
    }

    // Island body
    Item {
        id: islandContainer
        visible: !root.nebulaCollapsed
        objectName: "typing-island-container"
        // Grow the surface around the existing top-center anchor.
        property real layoutWidth: root.targetWidth
        property real layoutHeight: root.targetHeight
        width: layoutWidth
        height: layoutHeight
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.containerY

        Behavior on layoutWidth {
            enabled: Motion.enabled && (root.barNormallyVisible || root.isExpanded) && !root.retractingToHidden
            NumberAnimation {
                duration: root.currentMode === "typing" || root.previousMode === "typing" ? Math.min(180, Motion.enter) : (root.isExpanded ? root.morphDuration : root.morphCollapseDuration)
                easing.type: root.currentMode === "typing" || root.previousMode === "typing" ? Easing.OutQuint : Easing.InOutCubic
            }
        }

        Behavior on layoutHeight {
            enabled: Motion.enabled && (root.barNormallyVisible || root.isExpanded) && !root.retractingToHidden
            NumberAnimation {
                duration: root.currentMode === "typing" || root.previousMode === "typing" ? Math.min(180, Motion.enter) : (root.isExpanded ? root.morphDuration : root.morphCollapseDuration)
                easing.type: root.currentMode === "typing" || root.previousMode === "typing" ? Easing.OutQuint : Easing.InOutCubic
            }
        }

        opacity: {
            if (root.shouldBeRevealed)
                return 1.0;
            if (root.retractingToHidden && islandContainer.y > -root.targetHeight)
                return 1.0;
            return 0.0;
        }
        Behavior on opacity {
            enabled: Config.animDuration > 0
            NumberAnimation {
                duration: Config.animDuration / 2
                easing.type: Motion.enterCurve
            }
        }

        HoverHandler {
            id: islandHoverHandler
        }

        // Island body container
        StyledRect {
            id: islandBody
            barSurface: !root.isExpanded
            anchors.fill: parent
            variant: "bg"
            backgroundOpacity: BarAppearance.panelOpacity(root.isExpanded)
            topLeftRadius: 0
            topRightRadius: topLeftRadius
            border.width: 0

            Rectangle {
                anchors.fill: parent
                // Clip just the upper stroke at the bezel.
                anchors.topMargin: -border.width
                topLeftRadius: islandBody.topLeftRadius
                topRightRadius: islandBody.topRightRadius
                z: 1
                color: "transparent"
                bottomLeftRadius: islandBody.bottomLeftRadius
                bottomRightRadius: islandBody.bottomRightRadius
                border.width: Math.max(BarAppearance.borderWidth, root.currentMode === "typing" ? 1 : 0)
                border.color: root.currentMode === "typing" ? Qt.alpha(Colors.primary, 0.28) : BarAppearance.panelBorder(root.isExpanded)
            }

            Behavior on backgroundOpacity {
                enabled: Config.animDuration > 0
                NumberAnimation { duration: Config.animDuration; easing.type: Motion.enterCurve }
            }
            bottomLeftRadius: root.cornerRadius
            bottomRightRadius: islandBody.bottomLeftRadius

            enableShadow: root.currentMode !== "typing" && (root.isExpanded || root.retractingToHidden)
            enableBorder: true
            clip: true

            // A quiet wallpaper tint over the translucent pane, below all controls.
            StyledRect {
                anchors.fill: parent
                variant: "transparent"
                enableBorder: false
                topLeftRadius: islandBody.topLeftRadius
                topRightRadius: islandBody.topRightRadius
                bottomLeftRadius: islandBody.bottomLeftRadius
                bottomRightRadius: islandBody.bottomRightRadius
                color: root.currentMode === "typing" ? Qt.alpha(Colors.primary, BarAppearance.accent * 0.12) : BarAppearance.panelTint(root.isExpanded)
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: Math.min(parent.height, root.islandHeight)
                visible: root.isExpanded && islandContainer.y === 0 && root.currentMode !== "typing"
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(Colors.primary, 0.14) }
                    GradientStop { position: 1; color: Qt.alpha(Colors.primary, 0) }
                }
            }

            MouseArea {
                anchors.fill: parent
                // Absorb clicks on empty space so backdropArea doesn't collapse the island,
                // but dismiss any open dropdown/bar popup.
                onClicked: {
                    FocusGrabManager.clearTopGrab();
                    Visibilities.closeActiveBarPopup();
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // Compact activity bar
            // ═══════════════════════════════════════════════════════════════
            Item {
                id: collapsedView
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property real naturalWidth: collapsedRow.implicitWidth
                    + collapsedRow.anchors.leftMargin + collapsedRow.anchors.rightMargin
                width: Math.min(parent.width, naturalWidth)
                height: root.islandHeight
                visible: opacity > 0
                opacity: (root.currentMode === "collapsed" && !root.retractingToHidden) ? 1.0 : 0.0
                enabled: root.currentMode === "collapsed" && !root.retractingToHidden

                Behavior on opacity {
                    enabled: Config.animDuration > 0
                    NumberAnimation {
                        duration: root.currentMode === "collapsed" ? root.contentFadeInDuration : root.contentFadeOutDuration
                        easing.type: root.currentMode === "collapsed" ? Motion.enterCurve : Motion.feedbackCurve
                    }
                }

                RowLayout {
                    id: collapsedRow
                    anchors.fill: parent
                    anchors.leftMargin: Styling.fontSize(0)
                    anchors.rightMargin: Styling.fontSize(0)
                    spacing: Math.round(Styling.fontSize(0) * 0.7)

                    // Cover art and the track title share the media shortcut.
                    Item {
                        id: contextContainer
                        visible: !root.lyricsInBar
                        Layout.alignment: Qt.AlignVCenter
                        readonly property int artworkInset: root.isMediaPlaying ? artwork.width + Styling.spacing(7) : 0
                        Layout.maximumWidth: Styling.spacing(200)
                        implicitWidth: Math.min(artworkInset + fluidContextText.implicitWidth, Layout.maximumWidth)
                        implicitHeight: root.islandHeight
                        scale: contextMouse.pressed ? 0.94 : 1.0

                        Behavior on scale {
                            NumberAnimation {
                                duration: Config.animDuration > 0 ? Math.min(Config.animDuration, contextMouse.pressed ? 80 : 160) : 0
                                easing.type: Motion.enterCurve
                            }
                        }

                        ClippingRectangle {
                            id: artwork
                            visible: root.isMediaPlaying
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            width: Styling.spacing(22)
                            height: width
                            radius: Math.min(width / 2, root.cornerRadius)
                            color: Qt.alpha(Colors.primary, 0.16)

                            BarSymbol {
                                anchors.centerIn: parent
                                symbol: Icons.player
                                size: Styling.fontSize(-3)
                                visible: cover.status !== Image.Ready
                            }

                            Image {
                                id: cover
                                anchors.fill: parent
                                source: root.isMediaPlaying ? MprisController.activePlayer?.trackArtUrl ?? "" : ""
                                sourceSize: Qt.size(64, 64)
                                asynchronous: true
                                fillMode: Image.PreserveAspectCrop
                            }
                        }

                        FluidTextProgress {
                            id: fluidContextText
                            visible: !root.lyricsInBar
                            anchors.left: parent.left
                            anchors.leftMargin: contextContainer.artworkInset
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            height: Math.min(implicitHeight, parent.height)
                            text: root.contextLabel
                            fontFamily: Styling.shellStyle === "orbital" ? "Departure Mono" : Config.theme.font
                            pixelSize: Styling.fontSize(-1)
                            bold: true
                            elide: Text.ElideRight
                            verticalAlignment: Text.AlignVCenter
                            progress: (root.isMediaPlaying && MprisController.length > 0) ? MprisController.progress : 0.0
                            isPlaying: root.isMediaPlaying
                            baseColor: BarAppearance.foregroundColor
                            fillColor: BarAppearance.foregroundColor
                        }

                        MouseArea {
                            id: contextMouse
                            enabled: !root.lyricsInBar
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            hoverEnabled: true
                            onClicked: {
                                if (root.isMediaPlaying)
                                    root.expand("media");
                                else
                                    root.expand("apps");
                            }
                        }

                        StyledToolTip {
                            show: contextMouse.containsMouse
                            tooltipText: root.contextLabel
                            description: root.isMediaPlaying ? "Click for media controls" : "Click to launch an app"
                        }
                    }

                    // Separator
                    StyledRect {
                        visible: !root.lyricsInBar
                        variant: "transparent"
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 1
                        implicitHeight: Styling.fontSize(0)
                        radius: implicitWidth / 2
                        enableBorder: false
                        color: Qt.alpha(Colors.overSurfaceVariant, 0.22)
                    }

                    // Clock with an Orbit wire frame and Departure Mono digits
                    Item {
                        Layout.alignment: Qt.AlignVCenter
                        implicitHeight: root.islandHeight
                        implicitWidth: dateTimeRow.implicitWidth + Styling.spacing(14)
                        scale: dateMouse.pressed ? 0.96 : 1.0

                        Behavior on scale {
                            NumberAnimation {
                                duration: Config.animDuration > 0 ? Math.min(Config.animDuration, dateMouse.pressed ? 80 : 160) : 0
                                easing.type: Motion.enterCurve
                            }
                        }

                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: (root.islandHeight - Styling.fontSize(0) * 1.9) / 2
                            anchors.bottomMargin: anchors.topMargin
                            radius: Styling.radius(2)
                            // Carry the bar's accent into the frame instead of
                            // floating a neutral gray outline over the theme.
                            color: dateMouse.containsMouse
                                ? Qt.alpha(Colors.primary, 0.18)
                                : Qt.alpha(Colors.primary, 0.06)
                            border.width: 1
                            border.color: dateMouse.containsMouse
                                ? Colors.primary
                                : Qt.alpha(Colors.primary, 0.75)
                            Behavior on color {
                                enabled: Config.animDuration > 0
                                ColorAnimation { duration: Math.min(Config.animDuration, 150) }
                            }
                            Behavior on border.color {
                                enabled: Config.animDuration > 0
                                ColorAnimation { duration: Math.min(Config.animDuration, 150) }
                            }
                        }

                        FontMetrics {
                            id: clockMetrics
                            font: dateTimeRow.font
                        }

                        ClockText {
                            id: dateTimeRow
                            anchors.centerIn: parent
                            // Center the visible digits, including the chosen font's bearings.
                            readonly property rect inkBounds: clockMetrics.tightBoundingRect(clockValue)
                            anchors.alignWhenCentered: false
                            anchors.verticalCenterOffset: height / 2 - baselineOffset
                                - inkBounds.y - inkBounds.height / 2
                            clockValue: root.formattedTime
                            font.family: Styling.shellStyle === "orbital" ? "Departure Mono" : Config.theme.monoFont
                            font.pixelSize: Styling.fontSize(-1)
                            font.bold: true
                            color: BarAppearance.foregroundColor
                            renderType: Text.NativeRendering
                        }

                        MouseArea {
                            id: dateMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton) {
                                    root.expand("calendar");
                                } else {
                                    root.expand("dashboard");
                                }
                            }
                        }
                        StyledToolTip {
                            show: dateMouse.containsMouse
                            tooltipText: Qt.formatDate(new Date(), "dddd, MMMM d")
                            description: "Click for dashboard · Right-click for calendar"
                        }
                    }

                    // Separator
                    StyledRect {
                        variant: "transparent"
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 1
                        implicitHeight: Styling.fontSize(0)
                        radius: implicitWidth / 2
                        enableBorder: false
                        color: Qt.alpha(Colors.overSurfaceVariant, 0.22)
                    }

                    // Workspaces switcher shared with the default bar
                    RebosTaskbar {
                        Layout.alignment: Qt.AlignVCenter
                        bar: root
                        showBackground: false
                    }

                    // Separator before controls
                    StyledRect {
                        variant: "transparent"
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 1
                        implicitHeight: Styling.fontSize(0)
                        radius: implicitWidth / 2
                        enableBorder: false
                        color: Qt.alpha(Colors.overSurfaceVariant, 0.22)
                    }

                    ReleaseUpdateButton {}

                    AudioBatteryIndicator {
                        Layout.alignment: Qt.AlignVCenter
                        onActivated: root.expand("devices")
                    }

                    ConnectivityButtons {
                        Layout.alignment: Qt.AlignVCenter
                        onOpenPanel: mode => root.expand(mode)
                    }

                    // Separator before alerts
                    StyledRect {
                        visible: !Notifications.silent && (root.alertsCount > 0 || root.hasNotifications)
                        variant: "transparent"
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: 1
                        implicitHeight: Styling.fontSize(0)
                        radius: implicitWidth / 2
                        enableBorder: false
                        color: Qt.alpha(Colors.overSurfaceVariant, 0.22)
                    }

                    // Alerts indicator
                    Item {
                        visible: !Notifications.silent && (root.alertsCount > 0 || root.hasNotifications)
                        Layout.alignment: Qt.AlignVCenter
                        implicitWidth: alertsRow.implicitWidth
                        implicitHeight: alertsRow.implicitHeight
                        scale: alertsMouse.pressed ? 0.90 : 1.0

                        Behavior on scale {
                            NumberAnimation {
                                duration: alertsMouse.pressed ? Motion.press : Motion.feedback
                                easing.type: Motion.feedbackCurve
                            }
                        }

                        RowLayout {
                            id: alertsRow
                            anchors.fill: parent
                            spacing: Styling.spacing(4)

                            BarSymbol {
                                Layout.alignment: Qt.AlignVCenter
                                symbol: Icons.bell
                                size: Styling.fontSize(-1)
                                color: root.alertsCount > 0 ? Colors.primary : BarAppearance.foregroundColor
                            }

                            StyledText {
                                text: String(root.alertsCount)
                                font.family: Styling.shellStyle === "orbital" ? "Departure Mono" : Config.theme.monoFont
                                font.pixelSize: Styling.fontSize(-2)
                                font.bold: true
                                color: root.alertsCount > 0 ? Colors.primary : BarAppearance.foregroundColor
                                renderType: Text.NativeRendering
                            }
                        }

                        MouseArea {
                            id: alertsMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onClicked: mouse => {
                                if (mouse.button === Qt.RightButton)
                                    Notifications.toggleSilent();
                                else
                                    root.expand("alerts");
                            }
                        }
                    }

                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE -1: LIVE OSD BANNER (Volume / Brightness / Mic)
            // ═══════════════════════════════════════════════════════════════
            IslandOsdBanner {
                id: osdView
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                indicator: root.osdIndicator
                value: root.osdValue
                muted: root.osdMuted
                visible: opacity > 0
                opacity: root.currentMode === "osd" ? 1.0 : 0.0
                enabled: root.currentMode === "osd" && !root.retractingToHidden

                Behavior on opacity {
                    enabled: Config.animDuration > 0
                    NumberAnimation {
                        duration: (root.currentMode === "osd") ? root.contentFadeInDuration : root.contentFadeOutDuration
                        easing.type: (root.currentMode === "osd") ? Motion.enterCurve : Motion.feedbackCurve
                    }
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 0: LIVE NOTIFICATION BANNER (Dynamic Island Morph)
            // ═══════════════════════════════════════════════════════════════
            IslandNotificationBanner {
                id: notificationView
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                visible: opacity > 0
                opacity: (!Notifications.silent && root.currentMode === "notification" && root.hasNotifications && notificationView.activeNotif !== null) ? 1.0 : 0.0
                enabled: !Notifications.silent && root.currentMode === "notification" && root.hasNotifications && notificationView.activeNotif !== null && !root.retractingToHidden

                Behavior on opacity {
                    enabled: Config.animDuration > 0
                    NumberAnimation {
                        duration: (root.currentMode === "notification") ? root.contentFadeInDuration : root.contentFadeOutDuration
                        easing.type: (root.currentMode === "notification") ? Motion.enterCurve : Motion.feedbackCurve
                    }
                }

                onDismissRequested: {
                    root.collapse();
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 1: MAIN DASHBOARD HUB
            // ═══════════════════════════════════════════════════════════════
            FloatingWindow {
                id: readerWindow
                screen: root.screen
                title: "rebos_shell Reader"
                implicitWidth: Math.min(720 * root.typingScale, root.width - 32)
                implicitHeight: Math.min(900 * root.typingScale, root.height - 32)
                minimumSize: Qt.size(Math.min(360, root.width - 32), Math.min(320, root.height - 32))
                color: "transparent"
                BackgroundEffect.blurRegion: BlurRegion { target: readerSurface }
                StyledRect {
                    id: readerSurface
                    objectName: "reader-window-surface"
                    anchors.fill: parent
                    variant: "bg"
                    backgroundOpacity: BarAppearance.panelOpacity(true)
                    radius: root.cornerRadius
                    border.width: 1
                    border.color: Qt.alpha(Colors.primary, 0.28)
                }
                visible: typingView.pinned
                onClosed: { typingView.pinned = false; root.collapse(); }
            }

            ShellWidgets.TypingMenu {
                id: typingView
                parent: pinned ? readerWindow.contentItem : islandBody
                viewportWidth: root.width
                viewportHeight: root.height
                menuAnchorItem: pinned ? readerWindow.contentItem : islandBody
                // Lay out once at the destination size while the body morphs.
                // Revealing live, shrinking text made opening look like a reflow.
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                // Match the typing destination independently of currentMode.
                // Collapsing the bar must not shrink the parked text viewport.
                width: pinned ? parent.width : fullscreen ? root.typingFullscreenWidth : root.typingCompactWidth
                height: pinned ? parent.height : fullscreen ? root.height : Math.min(implicitHeight, root.height - 32)
                visible: pinned || root.currentMode === "typing"
                opacity: visible && (pinned || !root.retractingToHidden) ? 1 : 0
                Behavior on opacity {
                    enabled: Motion.enabled
                    // Reveal with the panel rather than waiting for its morph.
                    NumberAnimation { duration: Math.min(140, Motion.enter); easing.type: Easing.OutCubic }
                }
                enabled: visible && (pinned || !root.retractingToHidden)
                onPinRequested: {
                    readerMenu.close();
                    wordTools.close();
                    pinned = !pinned;
                    if (pinned) root.collapse();
                    else root.expand("typing");
                    Qt.callLater(() => typingView.focusPassage());
                }
                onBackRequested: { pinned = false; root.collapse(); }
            }

            IslandDashboard {
                id: dashboardView
                transformOrigin: Item.Top

                screen: root.screen
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, implicitHeight)
                visible: opacity > 0
                opacity: root.currentMode === "dashboard" ? 1.0 : 0.0
                enabled: root.currentMode === "dashboard" && !root.retractingToHidden

                Behavior on opacity {
                    enabled: Config.animDuration > 0
                    NumberAnimation {
                        duration: root.currentMode === "dashboard" ? root.contentFadeInDuration : root.contentFadeOutDuration
                        easing.type: root.currentMode === "dashboard" ? Motion.enterCurve : Motion.feedbackCurve
                    }
                }

                onOpenPower: Visibilities.togglePowerMenuForActive(root.screen.name)
                onOpenControls: root.expand("devices")
                onOpenWifi: root.currentMode = "wifi"
                onOpenBluetooth: root.currentMode = "bluetooth"
                onOpenStats: root.expand("stats")
                onOpenAlerts: root.currentMode = "alerts"
                onOpenWallpapers: root.currentMode = "wallpapers"
                onOpenWeather: root.currentMode = "weather"
                onOpenMedia: root.currentMode = "media"
                onOpenCalendar: root.currentMode = "calendar"
            }

            Loader {
                id: deviceMenu
                objectName: "island-lazy-devices"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, item?.implicitHeight ?? root.wifiHeight)
                active: root.currentMode === "devices" || root.fadingModes.includes("devices")

                sourceComponent: IslandControlsPage {
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "devices" ? 1 : 0
                    enabled: root.currentMode === "devices" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Motion.enabled
                        NumberAnimation {
                            duration: root.currentMode === "devices" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "devices" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 4: WI-FI NETWORKS PANEL (Image 2)
            // ═══════════════════════════════════════════════════════════════
            Loader {
                id: wifiView
                objectName: "island-lazy-wifi"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: root.wifiHeight
                // Keep the outgoing menu only until its fade completes.
                active: root.currentMode === "wifi" || root.fadingModes.indexOf("wifi") !== -1
                sourceComponent: IslandWifiPanel {
                    id: wifiContent
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    transformOrigin: Item.Top


                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "wifi" ? 1.0 : 0.0
                    enabled: root.currentMode === "wifi" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: root.currentMode === "wifi" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "wifi" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 4.5: BLUETOOTH PANEL
            // ═══════════════════════════════════════════════════════════════
            Loader {
                id: bluetoothView
                objectName: "island-lazy-bluetooth"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, item?.implicitHeight ?? root.islandHeight)
                // Keep the outgoing menu only until its fade completes.
                active: root.currentMode === "bluetooth" || root.fadingModes.indexOf("bluetooth") !== -1
                sourceComponent: IslandBluetoothPanel {
                    id: bluetoothContent
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    transformOrigin: Item.Top


                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "bluetooth" ? 1.0 : 0.0
                    enabled: root.currentMode === "bluetooth" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: root.currentMode === "bluetooth" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "bluetooth" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            Loader {
                id: statsView
                objectName: "island-lazy-stats"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(Styling.spacing(500), root.menuHeightLimit)
                active: root.currentMode === "stats" || root.fadingModes.includes("stats")
                enabled: root.currentMode === "stats" && !root.retractingToHidden
                visible: opacity > 0
                opacity: root.currentMode === "stats" ? 1 : 0
                Behavior on opacity {
                    enabled: Motion.enabled
                    NumberAnimation {
                        duration: root.currentMode === "stats" ? root.contentFadeInDuration : root.contentFadeOutDuration
                        easing.type: Motion.enterCurve
                    }
                }
                sourceComponent: CompactResources {
                    onBackRequested: root.expand("dashboard")
                    onCloseRequested: root.collapse()
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 5.5: ALERTS PANEL
            // ═══════════════════════════════════════════════════════════════
            Loader {
                id: alertsView
                objectName: "island-lazy-alerts"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, item?.implicitHeight ?? root.islandHeight)
                // Keep the outgoing menu only until its fade completes.
                active: root.currentMode === "alerts" || root.fadingModes.indexOf("alerts") !== -1
                sourceComponent: IslandAlertsPanel {
                    id: alertsContent
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    transformOrigin: Item.Top


                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "alerts" ? 1.0 : 0.0
                    enabled: root.currentMode === "alerts" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: root.currentMode === "alerts" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "alerts" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 5.6: WALLPAPERS PANEL
            // ═══════════════════════════════════════════════════════════════
            Loader {
                id: wallpapersView
                objectName: "island-lazy-wallpapers"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, item?.implicitHeight ?? root.islandHeight)
                // Keep the outgoing menu only until its fade completes.
                active: root.currentMode === "wallpapers" || root.fadingModes.indexOf("wallpapers") !== -1
                sourceComponent: IslandWallpaperPanel {
                    id: wallpapersContent
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    transformOrigin: Item.Top


                    screen: root.screen
                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "wallpapers" ? 1.0 : 0.0
                    enabled: root.currentMode === "wallpapers" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: root.currentMode === "wallpapers" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "wallpapers" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 5.8: WEATHER PANEL
            // ═══════════════════════════════════════════════════════════════
            Loader {
                id: weatherView
                objectName: "island-lazy-weather"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, item?.implicitHeight ?? root.islandHeight)
                // Keep the outgoing menu only until its fade completes.
                active: root.currentMode === "weather" || root.fadingModes.indexOf("weather") !== -1
                sourceComponent: IslandWeatherPanel {
                    id: weatherContent
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    transformOrigin: Item.Top


                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "weather" ? 1.0 : 0.0
                    enabled: root.currentMode === "weather" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: root.currentMode === "weather" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "weather" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 5.9: DEDICATED MEDIA CENTER
            // ═══════════════════════════════════════════════════════════════
            Loader {
                id: mediaCenterView
                objectName: "island-lazy-media"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, item?.implicitHeight ?? root.islandHeight)
                // Keep the outgoing menu only until its fade completes.
                active: root.currentMode === "media" || root.fadingModes.indexOf("media") !== -1
                sourceComponent: IslandMediaCenterPanel {
                    id: mediaContent
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    transformOrigin: Item.Top


                    reader: typingView
                    onOpenReaderRequested: root.expand("typing")
                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "media" ? 1.0 : 0.0
                    enabled: root.currentMode === "media" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: root.currentMode === "media" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "media" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 5.95: DEDICATED CALENDAR & DATE TIME
            // ═══════════════════════════════════════════════════════════════
            Loader {
                id: calendarView
                objectName: "island-lazy-calendar"
                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: Math.min(root.menuHeightLimit, item?.implicitHeight ?? root.islandHeight)
                // Keep the outgoing menu only until its fade completes.
                active: root.currentMode === "calendar" || root.fadingModes.indexOf("calendar") !== -1
                sourceComponent: IslandCalendarPanel {
                    id: calendarContent
                    property bool revealReady: false
                    Component.onCompleted: revealReady = true
                    transformOrigin: Item.Top


                    visible: opacity > 0
                    opacity: revealReady && root.currentMode === "calendar" ? 1.0 : 0.0
                    enabled: root.currentMode === "calendar" && !root.retractingToHidden

                    Behavior on opacity {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: root.currentMode === "calendar" ? root.contentFadeInDuration : root.contentFadeOutDuration
                            easing.type: root.currentMode === "calendar" ? Motion.enterCurve : Motion.feedbackCurve
                        }
                    }

                    onBackRequested: root.expand("dashboard")
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // EXPANDED STATE 6: APP LAUNCHER & PROJECT PICKER
            // ═══════════════════════════════════════════════════════════════
            Item {
                id: launcherViewWrapper
                transformOrigin: Item.Top

                anchors.top: parent.top
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.targetWidth
                height: implicitHeight
                implicitHeight: Math.max(1, Math.min(launcherView.implicitHeight + 16, root.height - 32))
                visible: opacity > 0
                opacity: (root.currentMode === "apps" || root.currentMode === "projects") ? 1.0 : 0.0
                enabled: (root.currentMode === "apps" || root.currentMode === "projects") && !root.retractingToHidden

                Behavior on opacity {
                    enabled: Config.animDuration > 0
                    NumberAnimation {
                        duration: (root.currentMode === "apps" || root.currentMode === "projects") ? root.contentFadeInDuration : root.contentFadeOutDuration
                        easing.type: (root.currentMode === "apps" || root.currentMode === "projects") ? Motion.enterCurve : Motion.feedbackCurve
                    }
                }

                LauncherView {
                    id: launcherView
                    anchors.top: parent.top
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.topMargin: 8
                    width: Math.max(0, launcherViewWrapper.width - 16)
                    height: Math.max(0, launcherViewWrapper.height - 16)
                }
            }
        }
    }
}
