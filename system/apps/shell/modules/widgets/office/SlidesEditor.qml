import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.theme

Item {
    id: root
    objectName: "slides-editor"

    property string filePath: ""
    property string statusText: ""
    property var slides: [{"title": "", "body": "", "notes": ""}]
    property int currentIndex: 0
    property bool presenting: false

    signal statusChanged(string text)

    function newDocument() {
        root.slides = [{"title": "", "body": "", "notes": ""}];
        root.currentIndex = 0;
        updateStatus();
    }

    function loadJson(jsonText) {
        try {
            const data = JSON.parse(jsonText || '{"slides":[{"title":"","body":"","notes":""}]}');
            root.slides = data.slides || [{"title": "", "body": "", "notes": ""}];
            root.currentIndex = 0;
        } catch (e) {
            root.slides = [{"title": "", "body": "", "notes": ""}];
            root.currentIndex = 0;
        }
        updateStatus();
    }

    function jsonContent() {
        return JSON.stringify({"slides": root.slides});
    }

    function updateStatus() {
        const count = root.slides.length;
        root.statusText = count + (count === 1 ? " slide" : " slides");
        root.statusChanged(root.statusText);
    }

    function currentSlide() {
        return root.slides[root.currentIndex] || root.slides[0];
    }

    function setSlideField(field, value) {
        const slide = currentSlide();
        if (!slide)
            return;
        if (slide[field] === value)
            return;
        slide[field] = value;
        // Reassign the array so bindings react.
        const copy = [];
        for (let i = 0; i < root.slides.length; ++i)
            copy.push(root.slides[i]);
        root.slides = copy;
        updateStatus();
    }

    function addSlide() {
        const copy = [];
        for (let i = 0; i < root.slides.length; ++i) {
            copy.push(root.slides[i]);
            if (i === root.currentIndex)
                copy.push({"title": "", "body": "", "notes": ""});
        }
        root.slides = copy;
        root.currentIndex = Math.min(root.currentIndex + 1, root.slides.length - 1);
        updateStatus();
    }

    function duplicateSlide() {
        const original = currentSlide();
        const copy = [];
        for (let i = 0; i < root.slides.length; ++i) {
            copy.push(root.slides[i]);
            if (i === root.currentIndex)
                copy.push({"title": original.title, "body": original.body, "notes": original.notes});
        }
        root.slides = copy;
        root.currentIndex = Math.min(root.currentIndex + 1, root.slides.length - 1);
        updateStatus();
    }

    function deleteSlide() {
        if (root.slides.length <= 1)
            return;
        const copy = [];
        for (let i = 0; i < root.slides.length; ++i)
            if (i !== root.currentIndex)
                copy.push(root.slides[i]);
        root.slides = copy;
        root.currentIndex = Math.min(root.currentIndex, root.slides.length - 1);
        updateStatus();
    }

    function moveSlideUp() {
        if (root.currentIndex <= 0)
            return;
        const copy = [];
        for (let i = 0; i < root.slides.length; ++i)
            copy.push(root.slides[i]);
        const tmp = copy[root.currentIndex];
        copy[root.currentIndex] = copy[root.currentIndex - 1];
        copy[root.currentIndex - 1] = tmp;
        root.slides = copy;
        root.currentIndex--;
    }

    function moveSlideDown() {
        if (root.currentIndex >= root.slides.length - 1)
            return;
        const copy = [];
        for (let i = 0; i < root.slides.length; ++i)
            copy.push(root.slides[i]);
        const tmp = copy[root.currentIndex];
        copy[root.currentIndex] = copy[root.currentIndex + 1];
        copy[root.currentIndex + 1] = tmp;
        root.slides = copy;
        root.currentIndex++;
    }

    function startPresent() {
        if (root.slides.length === 0)
            return;
        root.presenting = true;
        presentOverlay.forceActiveFocus();
    }

    function stopPresent() {
        root.presenting = false;
    }

    Component.onCompleted: updateStatus()

    ColumnLayout {
        id: mainLayout
        anchors.fill: parent
        spacing: Styling.spacing(12)

        RowLayout {
            spacing: Styling.spacing(8)
            ThemeButton { text: "Add"; onClicked: root.addSlide() }
            ThemeButton { text: "Duplicate"; onClicked: root.duplicateSlide() }
            ThemeButton { text: "Delete"; onClicked: root.deleteSlide() }
            ThemeButton { text: "Up"; onClicked: root.moveSlideUp() }
            ThemeButton { text: "Down"; onClicked: root.moveSlideDown() }
            Item { Layout.fillWidth: true }
            ThemeButton { text: "Present"; onClicked: root.startPresent() }
        }

        RowLayout {
            spacing: Styling.spacing(12)
            Layout.fillWidth: true
            Layout.fillHeight: true

            StyledRect {
                variant: "surface"
                radius: Styling.radius(0)
                Layout.preferredWidth: Styling.spacing(160)
                Layout.fillHeight: true

                ListView {
                    id: slideList
                    anchors.fill: parent
                    anchors.margins: Styling.spacing(8)
                    clip: true
                    model: root.slides
                    spacing: Styling.spacing(6)

                    delegate: StyledRect {
                        required property int index
                        required property var modelData

                        width: ListView.view.width
                        height: Styling.spacing(44)
                        variant: "surfaceVariant"
                        radius: Styling.radius(0)
                        border.width: root.currentIndex === index ? 2 : 1
                        border.color: root.currentIndex === index ? Colors.primary : Qt.alpha(Colors.outline, 0.2)

                        StyledText {
                            anchors.fill: parent
                            anchors.margins: Styling.spacing(8)
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: (index + 1) + ". " + (modelData.title || "Untitled")
                        }

                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.currentIndex = index
                        }
                    }
                }
            }

            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true

                StyledRect {
                    id: canvas
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height * 16 / 9)
                    height: width * 9 / 16
                    variant: "surface"
                    radius: Styling.radius(0)
                    border.width: Config.controlBorderWidth
                    border.color: Qt.alpha(Colors.outline, 0.3)

                    ColumnLayout {
                        anchors.fill: parent
                        anchors.margins: Styling.spacing(24)
                        spacing: Styling.spacing(12)

                        TextEdit {
                            id: titleEdit
                            Layout.fillWidth: true
                            text: root.currentSlide().title
                            wrapMode: TextEdit.Wrap
                            selectByMouse: true
                            color: Colors.overSurface
                            font.family: Config.theme.font
                            font.pixelSize: Styling.fontSize(3)
                            font.bold: true
                            horizontalAlignment: Text.AlignHCenter
                            Accessible.name: "Slide title"
                            onEditingFinished: root.setSlideField("title", text)
                            Keys.onTabPressed: bodyEdit.forceActiveFocus()
                        }

                        TextEdit {
                            id: bodyEdit
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            text: root.currentSlide().body
                            wrapMode: TextEdit.Wrap
                            selectByMouse: true
                            color: Colors.overSurface
                            font.family: Config.theme.font
                            font.pixelSize: Styling.fontSize(0)
                            Accessible.name: "Slide body"
                            onEditingFinished: root.setSlideField("body", text)
                        }
                    }
                }
            }

            ColumnLayout {
                Layout.preferredWidth: Styling.spacing(160)
                Layout.fillHeight: true
                spacing: Styling.spacing(8)

                StyledText { text: "Notes" }
                StyledRect {
                    variant: "surface"
                    radius: Styling.radius(0)
                    Layout.fillWidth: true
                    Layout.fillHeight: true

                    TextEdit {
                        id: notesEdit
                        anchors.fill: parent
                        anchors.margins: Styling.spacing(8)
                        text: root.currentSlide().notes
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        color: Colors.overSurface
                        font.family: Config.theme.font
                        font.pixelSize: Styling.fontSize(-1)
                        Accessible.name: "Speaker notes"
                        onEditingFinished: root.setSlideField("notes", text)
                    }
                }
            }
        }
    }

    Item {
        id: presentOverlay
        anchors.fill: parent
        visible: root.presenting
        z: 100
        focus: root.presenting

        StyledRect {
            variant: "bg"
            anchors.fill: parent

            StyledRect {
                anchors.centerIn: parent
                width: Math.min(parent.width - Styling.spacing(48), (parent.height - Styling.spacing(48)) * 16 / 9)
                height: width * 9 / 16
                variant: "surface"
                radius: Styling.radius(0)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Styling.spacing(32)
                    spacing: Styling.spacing(16)

                    StyledText {
                        Layout.fillWidth: true
                        text: root.currentSlide().title
                        font.pixelSize: Styling.fontSize(4)
                        font.bold: true
                        horizontalAlignment: Text.AlignHCenter
                    }

                    StyledText {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        text: root.currentSlide().body
                        wrapMode: TextEdit.Wrap
                        font.pixelSize: Styling.fontSize(1)
                    }
                }
            }

            StyledText {
                anchors {
                    right: parent.right
                    bottom: parent.bottom
                    margins: Styling.spacing(16)
                }
                text: (root.currentIndex + 1) + " / " + root.slides.length
                color: Colors.overSurfaceVariant
            }
        }

        Keys.onLeftPressed: root.currentIndex = Math.max(0, root.currentIndex - 1)
        Keys.onRightPressed: root.currentIndex = Math.min(root.slides.length - 1, root.currentIndex + 1)
        Keys.onEscapePressed: root.stopPresent()
    }
}
