import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.theme
import "writerFormat.js" as Format

ColumnLayout {
    id: root

    property string filePath: ""
    property string statusText: ""

    signal statusChanged(string text)

    spacing: Styling.spacing(8)

    function newDocument() {
        textArea.text = "<p><br></p>";
        textArea.cursorPosition = 0;
        updateStatus();
    }

    function loadHtml(html) {
        textArea.text = html || "<p><br></p>";
        textArea.cursorPosition = 0;
        updateStatus();
    }

    function htmlContent() {
        return textArea.text;
    }

    function plainContent() {
        return textArea.getText(0, textArea.length);
    }

    function updateStatus() {
        const plain = plainContent();
        root.statusText = Format.wordCount(plain) + " words, " + Format.charCount(plain) + " chars";
        root.statusChanged(root.statusText);
    }

    FormatBar {
        onBoldRequested: applyTag("b")
        onItalicRequested: applyTag("i")
        onUnderlineRequested: applyTag("u")
        onStrikeRequested: applyTag("s")
        onHeading1Requested: applyHeading(1)
        onHeading2Requested: applyHeading(2)
        onBodyRequested: applyHeading(0)
        onBulletRequested: applyBullet()
        onAlignLeftRequested: applyAlign("left")
        onAlignCenterRequested: applyAlign("center")
        onAlignRightRequested: applyAlign("right")
        onFontSizeUpRequested: changeFontSize(2)
        onFontSizeDownRequested: changeFontSize(-2)
        onUndoRequested: textArea.undo()
        onRedoRequested: textArea.redo()
    }

    StyledRect {
        Layout.fillWidth: true
        Layout.fillHeight: true
        variant: "surface"
        radius: Styling.radius(0)

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.margins: Styling.spacing(12)
            contentWidth: pageColumn.width
            contentHeight: pageColumn.height
            clip: true

            Column {
                id: pageColumn
                width: Math.min(820, flick.width)
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: Styling.spacing(12)

                StyledRect {
                    width: parent.width
                    height: Math.max(textArea.implicitHeight + Styling.spacing(32), flick.height - Styling.spacing(24))
                    variant: "internalbg"
                    radius: Styling.radius(0)

                    TextArea {
                        id: textArea
                        anchors.fill: parent
                        anchors.margins: Styling.spacing(16)
                        textFormat: TextEdit.RichText
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        font.family: Config.theme.font
                        font.pixelSize: Styling.fontSize(0)
                        color: Colors.overSurface
                        background: null
                        text: "<p><br></p>"
                        onTextChanged: Qt.callLater(root.updateStatus)

                        Shortcut { sequence: "Ctrl+B"; onActivated: applyTag("b") }
                        Shortcut { sequence: "Ctrl+I"; onActivated: applyTag("i") }
                        Shortcut { sequence: "Ctrl+U"; onActivated: applyTag("u") }
                        Shortcut { sequence: "Ctrl+Shift+S"; onActivated: applyTag("s") }
                    }
                }
            }
        }
    }

    function selectedHtml() {
        const start = textArea.selectionStart;
        const end = textArea.selectionEnd;
        if (start === end) return "";
        return textArea.getText(start, end);
    }

    function applyTag(tag) {
        const sel = selectedHtml();
        if (!sel) return;
        textArea.text = Format.toggleInline(textArea.text, sel, tag);
        updateStatus();
    }

    function applyHeading(level) {
        const sel = selectedHtml();
        if (!sel) return;
        if (level === 0) {
            textArea.text = Format.applyHeading(textArea.text, sel, 0).replace(/<h[1-6]/gi, "<p").replace(/<\/h[1-6]>/gi, "</p>");
        } else {
            textArea.text = Format.applyHeading(textArea.text, sel, level);
        }
        updateStatus();
    }

    function applyBullet() {
        const sel = selectedHtml();
        if (!sel) return;
        textArea.text = Format.applyBullet(textArea.text, sel);
        updateStatus();
    }

    function applyAlign(align) {
        const sel = selectedHtml();
        if (!sel) return;
        textArea.text = Format.applyAlignment(textArea.text, sel, align);
        updateStatus();
    }

    function changeFontSize(delta) {
        const sel = selectedHtml();
        if (!sel) return;
        textArea.text = Format.changeFontSize(textArea.text, sel, delta);
        updateStatus();
    }
}
