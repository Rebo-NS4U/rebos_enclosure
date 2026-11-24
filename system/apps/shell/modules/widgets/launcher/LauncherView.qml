import QtQuick
import QtQuick.Layouts
import Quickshell.Widgets
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.modules.theme
import qs.modules.components
import qs.modules.globals
import qs.modules.services
import qs.modules.widgets.projects
import qs.config

Item {
    id: root

    readonly property bool orbital: Styling.shellStyle === "orbital"
    property point lastPointerPosition: Qt.point(-1, -1)

    function rememberPointer(area: Item, x: real, y: real) {
        lastPointerPosition = area.mapToGlobal(x, y);
    }

    function pointerMoved(area: Item, x: real, y: real): bool {
        const position = area.mapToGlobal(x, y);
        const moved = position.x !== lastPointerPosition.x || position.y !== lastPointerPosition.y;
        lastPointerPosition = position;
        return moved;
    }
    
    implicitWidth: 600
    implicitHeight: 468
    
    focus: true

    onActiveFocusChanged: {
        if (activeFocus) {
            focusSearchInput();
        }
    }

    function switchMode() {
        appLauncher.expandedItemIndex = -1;
        appLauncher.selectedOptionIndex = 0;
        appLauncher.keyboardNavigation = false;
        GlobalStates.launcherMode =
            GlobalStates.launcherMode === "projects" ? "apps" : "projects";
        Qt.callLater(() => root.focusSearchInput());
    }

    // Focus on the next frame; retry only while the layer is acquiring focus.
    Timer {
        id: focusRetryTimer
        interval: 16
        repeat: true
        property int retries: 0
        onTriggered: {
            if (root.focusActiveSearchInput() || ++retries >= 10)
                stop();
        }
    }

    function focusSearchInput() {
        Qt.callLater(() => {
            if (!root.focusActiveSearchInput()) {
                focusRetryTimer.retries = 0;
                focusRetryTimer.restart();
            }
        });
    }

    function focusActiveSearchInput(): bool {
        if (!root.visible || !root.enabled)
            return false;
        if (GlobalStates.launcherMode === "projects") {
            projectPicker.focusSearchInput();
            return projectPicker.activeFocus;
        }
        return appLauncher.focusSearchInput();
    }

    Connections {
        target: GlobalStates

        function onLauncherModeChanged() {
            root.focusSearchInput();
        }

        function onLauncherSearchTextChanged() {
            // Imperative edits (such as Escape) can replace the text binding.
            // Always synchronize the retained view when a new opening resets state.
            searchInput.text = GlobalStates.launcherSearchText;
            appLauncher.searchText = GlobalStates.launcherSearchText;
        }
    }

    Component.onCompleted: {
        focusSearchInput();
    }

    // App launcher / run menu.
    Item {
        id: appLauncher
        anchors.fill: parent
        visible: GlobalStates.launcherMode === "apps"
        enabled: visible


        property string searchText: GlobalStates.launcherSearchText
        property bool showResults: searchText.length > 0
        property int selectedIndex: GlobalStates.launcherSelectedIndex

        // Options menu state (expandable list)
        property int expandedItemIndex: -1
        property int selectedOptionIndex: 0
        property bool keyboardNavigation: false

        // Animated model for smooth filtering
        property var filteredApps: []
        property var appsById: ({})
        property var extraResults: []
        readonly property bool providerOnly: /^(=|(?:g|google|files?)\s|\/|~\/)/i.test(searchText.trim())

        function mergeResults() {
            const apps = providerOnly ? [] : (searchText.length > 0
                ? AppSearch.fuzzyQuery(searchText) : AppSearch.getAllApps());
            const first = extraResults.filter(r => r.kind === "copy" || (r.kind === "open" && r.comment === "Default browser"));
            const rest = extraResults.filter(r => first.indexOf(r) < 0);
            filteredApps = first.concat(apps, rest);
        }

        readonly property bool browsing: searchText.length === 0 && expandedItemIndex < 0

        function selectTile(index) {
            if (!appsModel.count)
                return;
            selectedIndex = Math.max(0, Math.min(index, appsModel.count - 1));
            GlobalStates.launcherSelectedIndex = selectedIndex;
            resultsList.currentIndex = selectedIndex;
        }

        function updateFilteredApps() {
            extraResults = [];
            expandedItemIndex = -1;
            mergeResults();
            providerTimer.restart();
        }

        onFilteredAppsChanged: {
            resultsList.enableScrollAnimation = false;
            resultsList.positionViewAtBeginning();
            updateAppsModel();
            if (searchText.length > 0 && appsModel.count > 0) {
                const nextIndex = Math.max(0, Math.min(selectedIndex, appsModel.count - 1));
                GlobalStates.launcherSelectedIndex = nextIndex;
                selectedIndex = nextIndex;
                resultsList.currentIndex = nextIndex;
            }
            Qt.callLater(() => {
                resultsList.positionViewAtBeginning();
                resultsList.enableScrollAnimation = true;
            });
        }

        function updateAppsModel() {
            // Keep unchanged rows alive instead of destroying every delegate per keypress.
            const nextApps = filteredApps;
            const nextById = {};
            for (let i = 0; i < nextApps.length; i++) {
                const app = nextApps[i];
                nextById[app.id] = app;
                const row = {
                    appId: app.id, appName: app.name, appIcon: app.icon,
                    appComment: app.comment, appExecString: app.execString,
                    appCategories: app.categories, appRunInTerminal: app.runInTerminal,
                    resultKind: app.kind || "app",
                    actionVerb: app.verb ?? "Open"
                };
                if (i < appsModel.count && appsModel.get(i).appId === app.id) {
                    appsModel.set(i, row);
                    continue;
                }
                let existing = -1;
                for (let j = i + 1; j < appsModel.count; j++) {
                    if (appsModel.get(j).appId === app.id) {
                        existing = j;
                        break;
                    }
                }
                if (existing >= 0) {
                    appsModel.move(existing, i, 1);
                    appsModel.set(i, row);
                } else {
                    appsModel.insert(i, row);
                }
            }
            if (appsModel.count > nextApps.length)
                appsModel.remove(nextApps.length, appsModel.count - nextApps.length);
            appsById = nextById;
        }

        function executeApp(appId) {
            let app = appsById[appId];
            if (app && app.kind === "hint")
                return false;
            if (app && app.kind) {
                if (app.kind === "open")
                    Qt.openUrlExternally(app.target);
                else if (app.kind === "copy")
                    Quickshell.execDetached(["wl-copy", "--", app.target]);
            } else if (app && app.execute) {
                app.execute();
                // Record usage for sorting priority
                UsageTracker.recordUsage(appId);
            }
            return true;
        }

        ListModel {
            id: appsModel
        }

        Component.onCompleted: Qt.callLater(updateFilteredApps)

        Connections {
            target: UsageTracker
            function onUsageDataReady() {
                AppSearch.invalidateCache();
                appLauncher.updateFilteredApps();
            }
        }

        Connections {
            target: AppSearch
            function onListChanged() {
                Qt.callLater(appLauncher.updateFilteredApps);
            }
        }

        onSearchTextChanged: {
            updateFilteredApps();
        }

        onSelectedIndexChanged: {
            if (selectedIndex === -1 && resultsList.count > 0) {
                resultsList.positionViewAtBeginning();
            }

            // Close expanded options when selection changes to a different item
            if (expandedItemIndex >= 0 && selectedIndex !== expandedItemIndex) {
                expandedItemIndex = -1;
                selectedOptionIndex = 0;
                keyboardNavigation = false;
            }
        }

        function clearSearch() {
            GlobalStates.clearLauncherState();
            searchInput.focusInput();
        }

        function focusSearchInput() {
            return searchInput.focusInput();
        }

        function adjustScrollForExpandedItem(index) {
            if (index < 0 || index >= appsModel.count)
                return;

            // ListView owns the row positions, including origin shifts after
            // filtering/reuse and animated expanded heights.
            resultsList.positionViewAtIndex(index, ListView.Contain);
        }

        Behavior on height {
            enabled: Config.animDuration > 0
            NumberAnimation {
                duration: Config.animDuration
                easing.type: Easing.OutQuart
            }
        }

        Item {
            id: mainLayout
            anchors.fill: parent

            RowLayout {
                id: launcherHeader
                width: parent.width
                spacing: Styling.spacing(12)

                StyledText {
                    Layout.fillWidth: true
                    text: "Applications"
                    font.pixelSize: Styling.fontSize(4)
                    font.weight: Font.DemiBold
                    elide: Text.ElideRight
                }

                ThemeButton {
                    text: "Projects"
                    onClicked: root.switchMode()
                }
            }

            // Search input
            SearchInput {
                id: searchInput
                variant: "internalbg"
                width: parent.width
                anchors.bottom: keyboardHints.top
                anchors.bottomMargin: Styling.spacing(4)
                text: GlobalStates.launcherSearchText
                readonly property var answer: appLauncher.filteredApps[appLauncher.selectedIndex]
                placeholderText: "Find an app, file, or answer…"
                iconText: Icons.magnifyingGlass
                completionText: {
                    if (!text || !answer || answer.kind === "hint")
                        return "";
                    if (answer.kind === "copy")
                        return " = " + answer.name;
                    if (answer.name.toLowerCase().startsWith(text.toLowerCase()))
                        return answer.name.slice(text.length);
                    return "";
                }
                handleTabNavigation: true
                clearOnEscape: false

                onSearchTextChanged: text => {

                    GlobalStates.launcherSearchText = text;
                    appLauncher.searchText = text;

                    resultsList.enableScrollAnimation = false;

                    if (text.length > 0) {
                        GlobalStates.launcherSelectedIndex = 0;
                        appLauncher.selectedIndex = 0;
                        resultsList.currentIndex = 0;

                        resultsList.positionViewAtBeginning();
                    } else {
                        GlobalStates.launcherSelectedIndex = -1;
                        appLauncher.selectedIndex = -1;
                        resultsList.currentIndex = -1;

                        resultsList.positionViewAtBeginning();
                    }

                    Qt.callLater(() => {
                        resultsList.enableScrollAnimation = true;
                    });
                }

                onTabPressed: root.switchMode()
                onShiftTabPressed: root.switchMode()

                onAccepted: {
                    if (appLauncher.expandedItemIndex >= 0) {
                        // Execute selected option when menu is expanded
                        let selectedApp = appsModel.get(appLauncher.expandedItemIndex);
                        if (selectedApp) {
                            // Build options array
                            let options = [function () {
                                    if (appLauncher.executeApp(selectedApp.appId))
                                        Visibilities.setActiveModule("");
                                }, function () {
                                    // Create shortcut
                                    let desktopDir = Quickshell.env("XDG_DESKTOP_DIR") || Quickshell.env("HOME") + "/Desktop";
                                    let timestamp = Date.now();
                                    let fileName = selectedApp.appId + "-" + timestamp + ".desktop";
                                    let filePath = desktopDir + "/" + fileName;

                                    let desktopContent = "[Desktop Entry]\n" + "Version=1.0\n" + "Type=Application\n" + "Name=" + selectedApp.appName + "\n" + "Exec=" + selectedApp.appExecString + "\n" + "Icon=" + selectedApp.appIcon + "\n" + (selectedApp.appComment ? "Comment=" + selectedApp.appComment + "\n" : "") + (selectedApp.appCategories.length > 0 ? "Categories=" + selectedApp.appCategories.join(";") + ";\n" : "") + (selectedApp.appRunInTerminal ? "Terminal=true\n" : "Terminal=false\n");

                                    let writeCmd = "printf '%s' '" + desktopContent.replace(/'/g, "'\\''") + "' > \"" + filePath + "\" && chmod 755 \"" + filePath + "\" && gio set \"" + filePath + "\" metadata::trusted true";
                                    copyProcess.command = ["sh", "-c", writeCmd];
                                    copyProcess.running = true;
                                    appLauncher.expandedItemIndex = -1;
                                }];

                            if (appLauncher.selectedOptionIndex >= 0 && appLauncher.selectedOptionIndex < options.length) {
                                options[appLauncher.selectedOptionIndex]();
                            }
                        }
                    } else {
                        if (appLauncher.selectedIndex >= 0 && appLauncher.selectedIndex < appsModel.count) {
                            let selectedApp = appsModel.get(appLauncher.selectedIndex);
                            if (selectedApp) {
                                if (appLauncher.executeApp(selectedApp.appId))
                                    Visibilities.setActiveModule("");
                            }
                        }
                    }
                }

                onShiftAccepted: {
                    if (appLauncher.selectedIndex >= 0 && appLauncher.selectedIndex < resultsList.count
                            && appsModel.get(appLauncher.selectedIndex).resultKind === "app") {
                        // Toggle expanded state
                        if (appLauncher.expandedItemIndex === appLauncher.selectedIndex) {
                            appLauncher.expandedItemIndex = -1;
                            appLauncher.selectedOptionIndex = 0;
                            appLauncher.keyboardNavigation = false;
                        } else {
                            appLauncher.expandedItemIndex = appLauncher.selectedIndex;
                            appLauncher.selectedOptionIndex = 0;
                            appLauncher.keyboardNavigation = true;
                        }
                    }
                }

                onEscapePressed: {
                    if (appLauncher.expandedItemIndex >= 0) {
                        appLauncher.expandedItemIndex = -1;
                        appLauncher.selectedOptionIndex = 0;
                        appLauncher.keyboardNavigation = false;
                    } else if (searchInput.text.length > 0) {
                        searchInput.text = "";
                    } else {
                        Visibilities.setActiveModule("");
                    }
                }

                onLeftPressed: if (appLauncher.browsing) appLauncher.selectTile(appLauncher.selectedIndex - 1)
                onRightPressed: if (appLauncher.browsing) appLauncher.selectTile(appLauncher.selectedIndex + 1)

                onDownPressed: {
                    if (appLauncher.browsing) {
                        appLauncher.selectTile(appLauncher.selectedIndex < 0 ? 0 : appLauncher.selectedIndex + tileGrid.columns);
                        return;
                    }
                    if (appLauncher.expandedItemIndex >= 0) {
                        // Navigate options when menu is expanded (2 options)
                        if (appLauncher.selectedOptionIndex < 1) {
                            appLauncher.selectedOptionIndex++;
                            appLauncher.keyboardNavigation = true;
                        }
                    } else if (resultsList.count > 0) {

                        if (appLauncher.selectedIndex === -1) {
                            GlobalStates.launcherSelectedIndex = 0;
                            appLauncher.selectedIndex = 0;
                            resultsList.currentIndex = 0;
                        } else if (appLauncher.selectedIndex < resultsList.count - 1) {
                            GlobalStates.launcherSelectedIndex++;
                            appLauncher.selectedIndex++;
                            resultsList.currentIndex = appLauncher.selectedIndex;
                        }
                    }
                }

                onUpPressed: {
                    if (appLauncher.browsing) {
                        appLauncher.selectTile(appLauncher.selectedIndex - tileGrid.columns);
                        return;
                    }
                    if (appLauncher.expandedItemIndex >= 0) {
                        // Navigate options when menu is expanded
                        if (appLauncher.selectedOptionIndex > 0) {
                            appLauncher.selectedOptionIndex--;
                            appLauncher.keyboardNavigation = true;
                        }
                    } else if (appLauncher.selectedIndex > 0) {
                        GlobalStates.launcherSelectedIndex--;
                        appLauncher.selectedIndex--;
                        resultsList.currentIndex = appLauncher.selectedIndex;
                    } else if (appLauncher.selectedIndex === 0 && appLauncher.searchText.length === 0) {
                        GlobalStates.launcherSelectedIndex = -1;
                        appLauncher.selectedIndex = -1;
                        resultsList.currentIndex = -1;
                    }
                }

                onPageDownPressed: {
                    if (resultsList.count > 0) {
                        let visibleItems = appLauncher.browsing ? Math.max(1, Math.floor(tileGrid.height / tileGrid.cellHeight)) * tileGrid.columns : Math.floor(resultsList.height / 48);
                        let newIndex = Math.min(appLauncher.selectedIndex + visibleItems, resultsList.count - 1);
                        if (appLauncher.selectedIndex === -1) {
                            newIndex = Math.min(visibleItems - 1, resultsList.count - 1);
                        }
                        GlobalStates.launcherSelectedIndex = newIndex;
                        appLauncher.selectedIndex = newIndex;
                        resultsList.currentIndex = appLauncher.selectedIndex;
                    }
                }

                onPageUpPressed: {
                    if (resultsList.count > 0) {
                        let visibleItems = appLauncher.browsing ? Math.max(1, Math.floor(tileGrid.height / tileGrid.cellHeight)) * tileGrid.columns : Math.floor(resultsList.height / 48);
                        let newIndex = Math.max(appLauncher.selectedIndex - visibleItems, 0);
                        if (appLauncher.selectedIndex === -1) {
                            newIndex = Math.max(resultsList.count - visibleItems, 0);
                        }
                        GlobalStates.launcherSelectedIndex = newIndex;
                        appLauncher.selectedIndex = newIndex;
                        resultsList.currentIndex = appLauncher.selectedIndex;
                    }
                }

                onHomePressed: {
                    if (resultsList.count > 0) {
                        GlobalStates.launcherSelectedIndex = 0;
                        appLauncher.selectedIndex = 0;
                        resultsList.currentIndex = 0;
                    }
                }

                onEndPressed: {
                    if (resultsList.count > 0) {
                        GlobalStates.launcherSelectedIndex = resultsList.count - 1;
                        appLauncher.selectedIndex = resultsList.count - 1;
                        resultsList.currentIndex = appLauncher.selectedIndex;
                    }
                }
            }

            RowLayout {
                id: keyboardHints
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 24
                spacing: Styling.spacing(12)

                StyledText {
                    Layout.fillWidth: true
                    text: appsModel.count + (appLauncher.searchText.length > 0
                        ? (appsModel.count === 1 ? " match" : " matches")
                        : (appsModel.count === 1 ? " application" : " applications"))
                    color: Colors.outline
                    font.pixelSize: Styling.fontSize(-2)
                }
                StyledText {
                    text: "Tab Projects   ·   Esc Back"
                    color: Colors.outline
                    font.pixelSize: Styling.fontSize(-2)
                }
            }

            StyledRect {
                id: resultsPane
                visible: !appLauncher.browsing
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: launcherHeader.bottom
                anchors.bottom: searchInput.top
                anchors.topMargin: Styling.spacing(8)
                anchors.bottomMargin: Styling.spacing(4)
                variant: "pane"
                radius: Styling.radius(0)
            }

            Column {
                anchors.centerIn: resultsList
                width: resultsList.width - 32
                spacing: Styling.spacing(8)
                visible: appsModel.count === 0

                Text {
                    width: parent.width
                    text: "No results found"
                    horizontalAlignment: Text.AlignHCenter
                    color: Colors.overBackground
                    font.family: Config.theme.font
                    font.pixelSize: Config.theme.fontSize
                }
                Text {
                    width: parent.width
                    text: "Try another name or press Esc to clear"
                    horizontalAlignment: Text.AlignHCenter
                    color: Colors.outline
                    font.family: Config.theme.font
                    font.pixelSize: Styling.fontSize(-2)
                }
            }

            GridView {
                id: tileGrid
                anchors.fill: resultsPane
                readonly property int columns: Math.max(1, Math.floor(width / Styling.spacing(104)))
                cellWidth: width / columns
                cellHeight: Styling.spacing(100)
                clip: true
                visible: appLauncher.browsing
                boundsBehavior: Flickable.StopAtBounds
                model: visible ? appsModel : null
                currentIndex: appLauncher.selectedIndex
                onCurrentIndexChanged: {
                    if (currentIndex >= 0)
                        positionViewAtIndex(currentIndex, GridView.Contain);
                    else
                        positionViewAtBeginning();
                }

                delegate: Item {
                    required property int index
                    required property string appId
                    required property string appIcon
                    required property string appName
                    width: tileGrid.cellWidth
                    height: tileGrid.cellHeight

                    StyledRect {
                        id: tileFace
                        anchors.fill: parent
                        anchors.margins: Styling.spacing(3)
                        variant: index === appLauncher.selectedIndex ? "primary" : "pane"
                        radius: Styling.radius(0)

                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Styling.spacing(6)
                            spacing: Styling.spacing(3)
                            Image {
                                Layout.alignment: Qt.AlignHCenter
                                Layout.preferredWidth: Styling.spacing(40)
                                Layout.preferredHeight: Styling.spacing(40)
                                source: Quickshell.iconPath(appIcon, "application-x-executable")
                                fillMode: Image.PreserveAspectFit
                                mipmap: true
                            }
                            StyledText {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                text: appName
                                textFormat: Text.PlainText
                                color: tileFace.itemColor
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                font.pixelSize: Styling.fontSize(-1)
                                wrapMode: Text.Wrap
                                maximumLineCount: 2
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            onEntered: root.rememberPointer(this, mouseX, mouseY)
                            onPositionChanged: mouse => {
                                if (root.pointerMoved(this, mouse.x, mouse.y))
                                    appLauncher.selectTile(index);
                            }
                            onClicked: mouse => {
                                appLauncher.selectTile(index);
                                if (mouse.button === Qt.RightButton) {
                                    appLauncher.expandedItemIndex = index;
                                    appLauncher.selectedOptionIndex = 0;
                                    Qt.callLater(() => appLauncher.adjustScrollForExpandedItem(appLauncher.expandedItemIndex));
                                } else if (appLauncher.executeApp(appId)) {
                                    Visibilities.setActiveModule("");
                                }
                            }
                        }
                    }
                }
            }

            // Results list
            ListView {
                id: resultsList
                anchors.fill: resultsPane
                anchors.margins: Styling.spacing(6)
                visible: !appLauncher.browsing

                clip: true
                interactive: appLauncher.expandedItemIndex === -1
                cacheBuffer: 96
                reuseItems: true
                boundsBehavior: Flickable.StopAtBounds

                property bool isScrolling: dragging || flicking

                model: appsModel
                currentIndex: appLauncher.selectedIndex

                property bool enableScrollAnimation: true

                Behavior on contentY {
                    enabled: Config.animDuration > 0 && resultsList.enableScrollAnimation && !resultsList.moving
                    NumberAnimation {
                        duration: Config.animDuration / 2
                        easing.type: Easing.OutCubic
                    }
                }

                onCurrentIndexChanged: {
                    if (currentIndex !== appLauncher.selectedIndex) {
                        GlobalStates.launcherSelectedIndex = currentIndex;
                        appLauncher.selectedIndex = currentIndex;
                    }

                    if (currentIndex >= 0)
                        resultsList.positionViewAtIndex(currentIndex, ListView.Contain);
                }

                delegate: Item {
                    required property string actionVerb
                    required property string resultKind
                    required property string appId
                    required property string appName
                    required property string appIcon
                    required property string appComment
                    required property string appExecString
                    required property var appCategories
                    required property bool appRunInTerminal
                    required property int index

                    property bool isExpanded: index === appLauncher.expandedItemIndex

                    width: resultsList.width
                    height: {
                        let baseHeight = 48;
                        if (isExpanded) {
                            var listHeight = 36 * 2;
                            return baseHeight + 4 + listHeight + 8;
                        }
                        return baseHeight;
                    }


                    Behavior on height {
                        enabled: Config.animDuration > 0
                        NumberAnimation {
                            duration: Config.animDuration
                            easing.type: Easing.OutQuart
                        }
                    }

                    MouseArea {
                        id: mouseArea
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        height: isExpanded ? 48 : parent.height
                        hoverEnabled: !resultsList.isScrolling
                        acceptedButtons: Qt.LeftButton | Qt.RightButton

                        cursorShape: Qt.PointingHandCursor

                        onEntered: root.rememberPointer(mouseArea, mouseX, mouseY)
                        onPositionChanged: mouse => {
                            if (!root.pointerMoved(mouseArea, mouse.x, mouse.y) || resultsList.isScrolling)
                                return;
                            if (appLauncher.expandedItemIndex === -1) {
                                GlobalStates.launcherSelectedIndex = index;
                                appLauncher.selectedIndex = index;
                                resultsList.currentIndex = index;
                            }
                        }

                        onClicked: mouse => {
                            if (mouse.button === Qt.LeftButton) {
                                if (!isExpanded) {
                                    if (appLauncher.executeApp(appId))
                                        Visibilities.setActiveModule("");
                                }
                            } else if (mouse.button === Qt.RightButton && resultKind === "app") {
                                // Toggle expanded state
                                if (appLauncher.expandedItemIndex === index) {
                                    appLauncher.expandedItemIndex = -1;
                                    appLauncher.selectedOptionIndex = 0;
                                    appLauncher.keyboardNavigation = false;
                                    // Update selection to current hover position after closing
                                    GlobalStates.launcherSelectedIndex = index;
                                    appLauncher.selectedIndex = index;
                                    resultsList.currentIndex = index;
                                } else {
                                    appLauncher.expandedItemIndex = index;
                                    GlobalStates.launcherSelectedIndex = index;
                                    appLauncher.selectedIndex = index;
                                    resultsList.currentIndex = index;
                                    appLauncher.selectedOptionIndex = 0;
                                    appLauncher.keyboardNavigation = false;
                                }
                            }
                        }
                    }

                    // App content (icon and text)
                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 8
                        height: 32
                        spacing: Styling.spacing(12)

                        // App icon
                        Item {
                            visible: !root.orbital
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32

                            Image {
                                mipmap: true
                                id: appIconImage
                                anchors.fill: parent
                                sourceSize: Qt.size(32, 32)
                                source: Quickshell.iconPath(appIcon, "application-x-executable")
                                fillMode: Image.PreserveAspectFit
                                
                                onStatusChanged: {
                                    if (status === Image.Error) {
                                        source = "image://icon/image-missing";
                                    }
                                }
                            }

                            Tinted {
                                anchors.fill: parent
                                sourceItem: appIconImage
                            }
                        }

                        Rectangle {
                            visible: root.orbital
                            Layout.preferredWidth: Styling.spacing(7)
                            Layout.preferredHeight: width
                            radius: width / 2
                            color: appLauncher.selectedIndex === index ? Colors.primary : "transparent"
                            border.width: Config.controlBorderWidth
                            border.color: appLauncher.selectedIndex === index ? Colors.primary : Colors.outline
                        }

                        Column {
                            Layout.fillWidth: true
                            spacing: Styling.spacing(0)

                            Text {
                                renderType: Text.NativeRendering
                                font.hintingPreference: Font.PreferFullHinting
                                width: parent.width
                                textFormat: Text.PlainText
                                text: appName
                                color: {
                                    if (isExpanded) {
                                        return Styling.srItem("pane");
                                    } else if (appLauncher.selectedIndex === index) {
                                        return Styling.srItem(root.orbital ? "focus" : "primary");
                                    } else {
                                        return Styling.srItem("pane");
                                    }
                                }
                                font.family: Config.theme.font
                                font.pixelSize: Config.theme.fontSize
                                font.weight: Font.Bold
                                elide: Text.ElideRight

                                Behavior on color {
                                    enabled: Config.animDuration > 0
                                    ColorAnimation {
                                        duration: Config.animDuration / 2
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }

                            Text {
                                renderType: Text.NativeRendering
                                font.hintingPreference: Font.PreferFullHinting
                                width: parent.width
                                textFormat: Text.PlainText
                                text: appComment || ""
                                color: {
                                    if (isExpanded) {
                                        return Styling.srItem("pane");
                                    } else if (appLauncher.selectedIndex === index) {
                                        return Styling.srItem(root.orbital ? "focus" : "primary");
                                    } else {
                                        return Colors.outline;
                                    }
                                }
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(-2)
                                elide: Text.ElideRight
                                visible: text !== ""

                                Behavior on color {
                                    enabled: Config.animDuration > 0
                                    ColorAnimation {
                                        duration: Config.animDuration / 2
                                        easing.type: Easing.OutCubic
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: appLauncher.selectedIndex === index && !isExpanded && actionVerb.length > 0
                            implicitWidth: keyLabel.implicitWidth + Styling.spacing(16)
                            implicitHeight: keyLabel.implicitHeight + Styling.spacing(6)
                            radius: Styling.radius(-4)
                            color: "transparent"
                            border.width: root.orbital ? 0 : Config.controlBorderWidth
                            border.color: Qt.alpha(keyLabel.color, 0.5)
                            Text {
                                id: keyLabel
                                anchors.centerIn: parent
                                text: actionVerb + "  ↵"
                                color: Styling.srItem(root.orbital ? "focus" : "primary")
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(-1)
                                font.weight: Font.DemiBold
                            }
                        }
                    }

                    // Expandable options list
                    RowLayout {
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        anchors.bottomMargin: 8
                        spacing: Styling.spacing(4)
                        visible: isExpanded
                        opacity: isExpanded ? 1 : 0

                        Behavior on opacity {
                            enabled: Config.animDuration > 0
                            NumberAnimation {
                                duration: Config.animDuration
                                easing.type: Easing.OutQuart
                            }
                        }

                        ClippingRectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 36 * 2
                            color: Colors.background
                            radius: Styling.radius(0)

                            ListView {
                                id: optionsListView
                                anchors.fill: parent
                                clip: true
                                interactive: false
                                boundsBehavior: Flickable.StopAtBounds
                                model: [
                                    {
                                        text: "Launch",
                                        icon: Icons.launch,
                                        highlightColor: Styling.srItem("overprimary"),
                                        textColor: Styling.srItem("primary"),
                                        action: function () {
                                            if (appLauncher.executeApp(appId))
                                                Visibilities.setActiveModule("");
                                        }
                                    },
                                    {
                                        text: "Create Shortcut",
                                        icon: Icons.shortcut,
                                        highlightColor: Colors.secondary,
                                        textColor: Styling.srItem("secondary"),
                                        action: function () {
                                            let desktopDir = Quickshell.env("XDG_DESKTOP_DIR") || Quickshell.env("HOME") + "/Desktop";
                                            let timestamp = Date.now();
                                            let fileName = appId + "-" + timestamp + ".desktop";
                                            let filePath = desktopDir + "/" + fileName;

                                            let desktopContent = "[Desktop Entry]\n" + "Version=1.0\n" + "Type=Application\n" + "Name=" + appName + "\n" + "Exec=" + appExecString + "\n" + "Icon=" + appIcon + "\n" + (appComment ? "Comment=" + appComment + "\n" : "") + (appCategories.length > 0 ? "Categories=" + appCategories.join(";") + ";\n" : "") + (appRunInTerminal ? "Terminal=true\n" : "Terminal=false\n");

                                            let writeCmd = "printf '%s' '" + desktopContent.replace(/'/g, "'\\''") + "' > \"" + filePath + "\" && chmod 755 \"" + filePath + "\" && gio set \"" + filePath + "\" metadata::trusted true";
                                            copyProcess.command = ["sh", "-c", writeCmd];
                                            copyProcess.running = true;
                                            appLauncher.expandedItemIndex = -1;
                                        }
                                    }
                                ]
                                currentIndex: appLauncher.selectedOptionIndex
                                highlightFollowsCurrentItem: true
                                highlightRangeMode: ListView.ApplyRange
                                preferredHighlightBegin: 0
                                preferredHighlightEnd: height

                                highlight: StyledRect {
                                    variant: {
                                        if (optionsListView.currentIndex >= 0 && optionsListView.currentIndex < optionsListView.count) {
                                            var item = optionsListView.model[optionsListView.currentIndex];
                                            if (item && item.highlightColor) {
                                                if (item.highlightColor === Colors.secondary)
                                                    return "secondary";
                                                if (item.highlightColor === Colors.tertiary)
                                                    return "tertiary";
                                                if (item.highlightColor === Colors.error)
                                                    return "error";
                                                return "primary";
                                            }
                                        }
                                        return "primary";
                                    }
                                    radius: Styling.radius(0)
                                    visible: optionsListView.currentIndex >= 0
                                    z: -1
                                }

                                highlightMoveDuration: Config.animDuration > 0 ? Config.animDuration / 2 : 0
                                highlightMoveVelocity: -1
                                highlightResizeDuration: Config.animDuration / 2
                                highlightResizeVelocity: -1

                                delegate: Item {
                                    required property var modelData
                                    required property int index

                                    width: optionsListView.width
                                    height: 36

                                    Item {
                                        anchors.fill: parent

                                        RowLayout {

                                            anchors.fill: parent
                                            anchors.margins: 8
                                            spacing: Styling.spacing(8)

                                            Text {
                                                renderType: Text.NativeRendering
                                                font.hintingPreference: Font.PreferFullHinting
                                                text: modelData && modelData.icon ? modelData.icon : ""
                                                font.family: Icons.font
                                                font.pixelSize: Styling.fontSize(0)
                                                font.weight: Font.Bold
                                                textFormat: Text.RichText
                                                color: {
                                                    if (optionsListView.currentIndex === index && modelData && modelData.textColor) {
                                                        return modelData.textColor;
                                                    }
                                                    return Colors.overSurface;
                                                }

                                                Behavior on color {
                                                    enabled: Config.animDuration > 0
                                                    ColorAnimation {
                                                        duration: Config.animDuration / 2
                                                        easing.type: Easing.OutQuart
                                                    }
                                                }
                                            }

                                            Text {
                                                renderType: Text.NativeRendering
                                                font.hintingPreference: Font.PreferFullHinting
                                                Layout.fillWidth: true
                                                text: modelData && modelData.text ? modelData.text : ""
                                                font.family: Config.theme.font
                                                font.pixelSize: Config.theme.fontSize
                                                font.weight: optionsListView.currentIndex === index ? Font.Bold : Font.Normal
                                                color: {
                                                    if (optionsListView.currentIndex === index && modelData && modelData.textColor) {
                                                        return modelData.textColor;
                                                    }
                                                    return Colors.overSurface;
                                                }
                                                elide: Text.ElideRight
                                                maximumLineCount: 1

                                                Behavior on color {
                                                    enabled: Config.animDuration > 0
                                                    ColorAnimation {
                                                        duration: Config.animDuration / 2
                                                        easing.type: Easing.OutQuart
                                                    }
                                                }
                                            }
                                        }

                                        MouseArea {
                                            id: optionMouseArea
                                            anchors.fill: parent
                                            hoverEnabled: true
                                            cursorShape: Qt.PointingHandCursor

                                            onEntered: root.rememberPointer(optionMouseArea, mouseX, mouseY)
                                            onPositionChanged: mouse => {
                                                if (!root.pointerMoved(optionMouseArea, mouse.x, mouse.y))
                                                    return;
                                                optionsListView.currentIndex = index;
                                                appLauncher.selectedOptionIndex = index;
                                                appLauncher.keyboardNavigation = false;
                                            }

                                            onClicked: {
                                                if (modelData && modelData.action) {
                                                    modelData.action();
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                highlight: Item {
                    width: resultsList.width
                    // Let ListView track the selected delegate's actual geometry.
                    // Summing row heights loses the view's origin after model moves.
                    onHeightChanged: {
                        if (appLauncher.expandedItemIndex >= 0) {
                            Qt.callLater(() => {
                                appLauncher.adjustScrollForExpandedItem(appLauncher.expandedItemIndex);
                            });
                        }
                    }

                    StyledRect {
                        anchors.fill: parent
                        variant: {
                            if (appLauncher.expandedItemIndex >= 0 && appLauncher.selectedIndex === appLauncher.expandedItemIndex) {
                                return "pane";
                            } else {
                                return root.orbital ? "focus" : "primary";
                            }
                        }
                        radius: Styling.radius(4)
                        visible: appLauncher.selectedIndex >= 0
                    }
                }

                highlightFollowsCurrentItem: true
                highlightMoveDuration: Config.animDuration > 0 ? Config.animDuration / 2 : 0
                highlightMoveVelocity: -1
                highlightResizeDuration: Config.animDuration > 0 ? Config.animDuration : 0
                highlightResizeVelocity: -1
            }
        }

        Timer {
            id: providerTimer
            interval: 120
            onTriggered: {
                if (!appLauncher.searchText.trim())
                    return;
                if (providerProcess.running) {
                    restart();
                    return;
                }
                providerProcess.command = ["python3",
                    Qt.resolvedUrl("../../../scripts/launcher_search.py").toString().replace("file://", ""),
                    appLauncher.searchText];
                providerProcess.running = true;
            }
        }

        Process {
            id: providerProcess
            stdout: StdioCollector {
                onStreamFinished: {
                    try {
                        const response = JSON.parse(text);
                        if (response.query === appLauncher.searchText) {
                            appLauncher.extraResults = response.results;
                            appLauncher.mergeResults();
                        }
                    } catch (error) {
                        console.warn("Launcher search:", error);
                    }
                }
            }
        }

        Process {
            id: copyProcess
            running: false

            onExited: function (code) {}
        }
    }

    ProjectPickerView {
        id: projectPicker
        anchors.fill: parent
        visible: GlobalStates.launcherMode === "projects"
        enabled: visible

        onModeSwitchRequested: root.switchMode()
    }

}
