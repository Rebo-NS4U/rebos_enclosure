import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Window
import qs.config
import qs.modules.components
import qs.modules.theme

ColumnLayout {
    id: root

    property string filePath: ""
    property string statusText: ""
    property var slides: [emptySlide()]
    property int currentSlide: 0
    property bool presenting: false
    property int presentationIndex: 0
    property bool syncingEditors: false

    signal statusChanged(string text)

    spacing: Styling.spacing(8)

    function emptySlide() {
        return { title: "", body: "", notes: "" };
    }

    function slideAt(index) {
        return index >= 0 && index < root.slides.length ? root.slides[index] : emptySlide();
    }

    function newDocument() {
        root.presenting = false;
        root.slides = [emptySlide()];
        root.currentSlide = 0;
        root.presentationIndex = 0;
        refreshEditors();
        updateStatus();
    }

    function loadDeck(deck) {
        if (!deck || !Array.isArray(deck.slides))
            return false;
        const next = [];
        for (let i = 0; i < deck.slides.length; i++) {
            const slide = deck.slides[i] || {};
            next.push({
                title: String(slide.title ?? ""),
                body: String(slide.body ?? ""),
                notes: String(slide.notes ?? "")
            });
        }
        root.presenting = false;
        root.slides = next.length ? next : [emptySlide()];
        root.currentSlide = 0;
        root.presentationIndex = 0;
        refreshEditors();
        updateStatus();
        return true;
    }

    function loadJson(json) {
        try {
            if (!loadDeck(JSON.parse(json))) {
                setStatus("Could not open deck: missing slides");
                return false;
            }
            return true;
        } catch (error) {
            setStatus("Could not open deck: " + error.message);
            return false;
        }
    }

    function deckData() {
        const result = [];
        for (let i = 0; i < root.slides.length; i++) {
            const slide = root.slides[i];
            result.push({
                title: String(slide.title ?? ""),
                body: String(slide.body ?? ""),
                notes: String(slide.notes ?? "")
            });
        }
        return { slides: result };
    }

    function jsonContent() {
        return JSON.stringify(deckData(), null, 2);
    }

    function setStatus(text) {
        root.statusText = text;
        root.statusChanged(text);
    }

    function updateStatus() {
        setStatus("Slide " + (root.currentSlide + 1) + " of " + root.slides.length);
    }

    function refreshEditors() {
        const slide = slideAt(root.currentSlide);
        root.syncingEditors = true;
        titleEdit.text = slide.title;
        bodyEdit.text = slide.body;
        notesField.text = slide.notes;
        titleEdit.cursorPosition = 0;
        bodyEdit.cursorPosition = 0;
        root.syncingEditors = false;
    }

    function updateSlide(field, value) {
        if (root.syncingEditors || root.slides.length === 0)
            return;
        const next = root.slides.slice();
        const slide = slideAt(root.currentSlide);
        const updated = { title: slide.title, body: slide.body, notes: slide.notes };
        updated[field] = String(value);
        next[root.currentSlide] = updated;
        root.slides = next;
    }

    function selectSlide(index) {
        if (index < 0 || index >= root.slides.length)
            return;
        root.currentSlide = index;
        thumbnailList.positionViewAtIndex(index, ListView.Contain);
    }

    function addSlide() {
        const next = root.slides.slice();
        const index = root.currentSlide + 1;
        next.splice(index, 0, emptySlide());
        root.slides = next;
        root.currentSlide = index;
        refreshEditors();
        updateStatus();
    }

    function duplicateSlide() {
        const slide = slideAt(root.currentSlide);
        const copy = { title: slide.title, body: slide.body, notes: slide.notes };
        const next = root.slides.slice();
        const index = root.currentSlide + 1;
        next.splice(index, 0, copy);
        root.slides = next;
        root.currentSlide = index;
        refreshEditors();
        updateStatus();
    }

    function deleteSlide() {
        if (root.slides.length <= 1)
            return;
        const next = root.slides.slice();
        next.splice(root.currentSlide, 1);
        root.slides = next;
        root.currentSlide = Math.min(root.currentSlide, next.length - 1);
        refreshEditors();
        updateStatus();
    }

    function moveSlide(direction) {
        const destination = root.currentSlide + direction;
        if (destination < 0 || destination >= root.slides.length)
            return;
        const next = root.slides.slice();
        const slide = next[root.currentSlide];
        next[root.currentSlide] = next[destination];
        next[destination] = slide;
        root.slides = next;
        root.currentSlide = destination;
        refreshEditors();
        updateStatus();
    }

    function startPresentation() {
        root.presentationIndex = root.currentSlide;
        root.presenting = true;
    }

    function stopPresentation() {
        root.presenting = false;
        root.currentSlide = root.presentationIndex;
        refreshEditors();
        updateStatus();
    }

    function previousPresentedSlide() {
        root.presentationIndex = Math.max(0, root.presentationIndex - 1);
    }

    function nextPresentedSlide() {
        root.presentationIndex = Math.min(root.slides.length - 1, root.presentationIndex + 1);
    }

    onCurrentSlideChanged: {
        refreshEditors();
        updateStatus();
        if (thumbnailList.currentIndex !== root.currentSlide)
            thumbnailList.currentIndex = root.currentSlide;
    }

    Component.onCompleted: {
        refreshEditors();
        updateStatus();
    }

    RowLayout {
        Layout.fillWidth: true
        spacing: Styling.spacing(6)

        ThemeButton {
            text: "Add"
            onClicked: root.addSlide()
        }
        ThemeButton {
            text: "Duplicate"
            onClicked: root.duplicateSlide()
        }
        ThemeButton {
            text: "Delete"
            danger: true
            enabled: root.slides.length > 1
            onClicked: root.deleteSlide()
        }
        Separator {
            vert: true
            Layout.fillHeight: false
            Layout.preferredHeight: Styling.spacing(24)
            Layout.alignment: Qt.AlignVCenter
        }
        ThemeButton {
            text: "Move up"
            enabled: root.currentSlide > 0
            onClicked: root.moveSlide(-1)
        }
        ThemeButton {
            text: "Move down"
            enabled: root.currentSlide < root.slides.length - 1
            onClicked: root.moveSlide(1)
        }
        Item { Layout.fillWidth: true }
        ThemeButton {
            id: presentButton
            text: "Present"
            emphasized: true
            onClicked: root.startPresentation()

            StyledToolTip {
                parent: presentButton
                show: presentButton.hovered
                tooltipText: "Present slides"
                description: "Arrow keys to navigate · Escape to exit"
            }
        }
    }

    RowLayout {
        Layout.fillWidth: true
        Layout.fillHeight: true
        spacing: Styling.spacing(12)

        StyledRect {
            Layout.preferredWidth: Styling.spacing(208)
            Layout.minimumWidth: Styling.spacing(156)
            Layout.fillHeight: true
            variant: "surface"
            radius: Styling.radius(0)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Styling.spacing(8)
                spacing: Styling.spacing(8)

                RowLayout {
                    Layout.fillWidth: true
                    StyledText {
                        text: "Slides"
                        font.bold: true
                        color: Colors.overSurface
                    }
                    Item { Layout.fillWidth: true }
                    StyledText {
                        text: root.slides.length
                        color: Colors.overSurfaceVariant
                        font.pixelSize: Styling.fontSize(-1)
                    }
                }

                ListView {
                    id: thumbnailList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: Styling.spacing(8)
                    model: root.slides
                    currentIndex: root.currentSlide
                    boundsBehavior: Flickable.StopAtBounds
                    Accessible.name: "Slide thumbnails"

                    onCurrentIndexChanged: {
                        if (currentIndex >= 0 && currentIndex < root.slides.length && currentIndex !== root.currentSlide)
                            root.currentSlide = currentIndex;
                    }

                    delegate: ThemeButton {
                        id: slideButton
                        required property int index
                        required property var modelData
                        width: thumbnailList.width
                        height: Styling.spacing(88)
                        padding: Styling.spacing(6)
                        text: ""
                        checkable: true
                        checked: root.currentSlide === index
                        Accessible.name: "Slide " + (index + 1) + (modelData.title ? ": " + modelData.title : ": Untitled")
                        onClicked: root.selectSlide(index)

                        contentItem: RowLayout {
                            spacing: Styling.spacing(8)

                            StyledText {
                                Layout.alignment: Qt.AlignTop
                                Layout.preferredWidth: Styling.spacing(20)
                                text: slideButton.index + 1
                                color: slideButton.background.itemColor
                                font.pixelSize: Styling.fontSize(-1)
                                horizontalAlignment: Text.AlignHCenter
                            }

                            StyledRect {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                variant: "internalbg"
                                radius: Styling.radius(-4)
                                border.width: Config.controlBorderWidth
                                border.color: slideButton.checked ? Colors.primary : Qt.alpha(Colors.outline, 0.3)

                                ColumnLayout {
                                    anchors.fill: parent
                                    anchors.margins: Styling.spacing(8)
                                    spacing: Styling.spacing(5)

                                    StyledText {
                                        Layout.fillWidth: true
                                        text: slideButton.modelData.title || "Untitled slide"
                                        color: Colors.overSurface
                                        font.pixelSize: Styling.fontSize(-1)
                                        font.bold: true
                                        elide: Text.ElideRight
                                    }
                                    StyledText {
                                        Layout.fillWidth: true
                                        Layout.fillHeight: true
                                        text: slideButton.modelData.body
                                        visible: text !== ""
                                        color: Colors.overSurfaceVariant
                                        font.pixelSize: Styling.fontSize(-3)
                                        wrapMode: Text.Wrap
                                        elide: Text.ElideRight
                                        maximumLineCount: 3
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: Styling.spacing(8)

            Item {
                id: canvasStage
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: Styling.spacing(120)

                StyledRect {
                    id: slideCanvas
                    anchors.centerIn: parent
                    width: Math.max(0, Math.min(parent.width, parent.height * 16 / 9))
                    height: width * 9 / 16
                    variant: "internalbg"
                    radius: Styling.radius(0)
                    border.width: Config.controlBorderWidth
                    border.color: titleEdit.activeFocus || bodyEdit.activeFocus ? Colors.primary : Qt.alpha(Colors.outline, 0.35)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Styling.spacing(24)
                        spacing: Styling.spacing(12)

                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Styling.spacing(62)
                            clip: true

                            StyledText {
                                anchors.fill: parent
                                visible: titleEdit.text === "" && !titleEdit.activeFocus
                                text: "Slide title"
                                color: Colors.overSurfaceVariant
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(7)
                                font.bold: true
                                verticalAlignment: Text.AlignVCenter
                            }
                            TextEdit {
                                id: titleEdit
                                anchors.fill: parent
                                color: Colors.overSurface
                                selectionColor: Colors.primary
                                selectedTextColor: Colors.overPrimary
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(7)
                                font.bold: true
                                wrapMode: TextEdit.Wrap
                                verticalAlignment: TextEdit.AlignVCenter
                                selectByMouse: true
                                activeFocusOnTab: true
                                Accessible.name: "Slide title"
                                onTextChanged: root.updateSlide("title", text)
                            }
                        }

                        Separator { Layout.fillWidth: true }

                        Flickable {
                            id: bodyFlick
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            contentWidth: width
                            contentHeight: bodyEdit.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            StyledText {
                                width: bodyFlick.width
                                visible: bodyEdit.text === "" && !bodyEdit.activeFocus
                                text: "Add slide content"
                                color: Colors.overSurfaceVariant
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(1)
                                wrapMode: Text.Wrap
                            }
                            TextEdit {
                                id: bodyEdit
                                width: bodyFlick.width
                                height: Math.max(bodyFlick.height, paintedHeight)
                                color: Colors.overSurface
                                selectionColor: Colors.primary
                                selectedTextColor: Colors.overPrimary
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(1)
                                wrapMode: TextEdit.Wrap
                                selectByMouse: true
                                activeFocusOnTab: true
                                Accessible.name: "Slide body"
                                onTextChanged: root.updateSlide("body", text)
                            }
                        }
                    }
                }
            }

            StyledText {
                text: "Speaker notes"
                color: Colors.overSurfaceVariant
                font.pixelSize: Styling.fontSize(-1)
            }
            ThemeTextField {
                id: notesField
                Layout.fillWidth: true
                placeholderText: "Add speaker notes…"
                Accessible.name: "Speaker notes"
                onTextChanged: root.updateSlide("notes", text)
            }
        }
    }

    Window {
        id: presenterWindow
        objectName: "slides-presentation"
        title: "Slide presentation"
        visible: root.presenting
        width: Screen.width
        height: Screen.height
        flags: Qt.FramelessWindowHint
        color: Colors.background

        onClosing: event => {
            root.presenting = false;
            event.accepted = true;
        }
        onVisibleChanged: {
            if (visible) {
                showFullScreen();
                Qt.callLater(() => presentationFocus.forceActiveFocus());
            }
        }

        StyledRect {
            anchors.fill: parent
            variant: "bg"
            radius: Styling.radius(0)

            Item {
                id: presentationFocus
                anchors.fill: parent
                focus: true

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Escape) {
                        root.stopPresentation();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Left || event.key === Qt.Key_Up) {
                        root.previousPresentedSlide();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Right || event.key === Qt.Key_Down || event.key === Qt.Key_Space) {
                        root.nextPresentedSlide();
                        event.accepted = true;
                    } else if (event.key === Qt.Key_Home) {
                        root.presentationIndex = 0;
                        event.accepted = true;
                    } else if (event.key === Qt.Key_End) {
                        root.presentationIndex = root.slides.length - 1;
                        event.accepted = true;
                    }
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Styling.spacing(24)
                    spacing: Styling.spacing(16)

                    RowLayout {
                        Layout.fillWidth: true
                        StyledText {
                            text: "Slide " + (root.presentationIndex + 1) + " of " + root.slides.length
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        ThemeButton {
                            text: "Exit presentation"
                            onClicked: root.stopPresentation()
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        StyledRect {
                            anchors.centerIn: parent
                            width: Math.max(0, Math.min(parent.width, parent.height * 16 / 9))
                            height: width * 9 / 16
                            variant: "internalbg"
                            radius: Styling.radius(0)
                            border.width: Config.controlBorderWidth
                            border.color: Qt.alpha(Colors.outline, 0.35)

                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: Styling.spacing(48)
                                spacing: Styling.spacing(20)

                                StyledText {
                                    Layout.fillWidth: true
                                    text: root.slideAt(root.presentationIndex).title || "Untitled slide"
                                    color: Colors.overSurface
                                    font.pixelSize: Styling.fontSize(12)
                                    font.bold: true
                                    wrapMode: Text.Wrap
                                }
                                Separator { Layout.fillWidth: true }
                                StyledText {
                                    Layout.fillWidth: true
                                    Layout.fillHeight: true
                                    text: root.slideAt(root.presentationIndex).body
                                    color: Colors.overSurface
                                    font.pixelSize: Styling.fontSize(3)
                                    wrapMode: Text.Wrap
                                    verticalAlignment: Text.AlignTop
                                    clip: true
                                }
                            }
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        ThemeButton {
                            text: "Previous"
                            enabled: root.presentationIndex > 0
                            onClicked: root.previousPresentedSlide()
                        }
                        ThemeButton {
                            text: "Next"
                            emphasized: true
                            enabled: root.presentationIndex < root.slides.length - 1
                            onClicked: root.nextPresentedSlide()
                        }
                        Item { Layout.fillWidth: true }
                        StyledText {
                            text: "Arrow keys to navigate · Escape to exit"
                            color: Colors.overSurfaceVariant
                            font.pixelSize: Styling.fontSize(-1)
                        }
                    }
                }
            }
        }
    }
}
