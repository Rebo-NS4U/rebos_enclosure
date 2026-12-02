import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.theme
import "writerFormat.js" as WriterFormat

FocusScope {
    id: root
    objectName: "writer-editor"

    property alias text: editor.text
    property alias textEdit: editor
    property alias formatBar: toolbar
    property string filePath: ""
    property bool shortcutsEnabled: true
    property int wordCount: 0
    property int characterCount: 0
    property string statusText: wordCount + (wordCount === 1 ? " word · " : " words · ")
        + characterCount + (characterCount === 1 ? " character" : " characters")
    property bool boldActive: false
    property bool italicActive: false
    property bool underlineActive: false
    property bool strikeActive: false
    property string blockStyle: "body"
    property int textAlignment: Text.AlignLeft
    property real documentFontSize: Styling.fontSize(0)

    signal saveRequested()
    signal statusChanged(string text)

    onStatusTextChanged: statusChanged(statusText)

    function newDocument() {
        editor.text = "";
        editor.cursorPosition = 0;
        focusEditor();
    }

    function loadHtml(html) {
        editor.text = html || "";
        editor.cursorPosition = 0;
        refreshStatus();
    }

    function htmlContent() {
        return editor.text;
    }

    function plainContent() {
        return editor.getText(0, editor.length);
    }

    function refreshStatus() {
        const plainText = editor.getText(0, editor.length);
        wordCount = WriterFormat.wordCount(plainText);
        characterCount = plainText.length;
    }

    function focusEditor() {
        editor.forceActiveFocus(Qt.OtherFocusReason);
    }

    function replaceRange(start, end, html, plainLength) {
        editor.remove(start, end);
        editor.insert(start, html);
        editor.select(start, start + plainLength);
        focusEditor();
        refreshStatus();
    }

    function applyInlineFormat(format) {
        const start = editor.selectionStart;
        const end = editor.selectionEnd;
        if (start < 0 || end <= start) {
            focusEditor();
            return;
        }
        const stateProperty = format + "Active";
        const enable = !root[stateProperty];
        const plainText = editor.selectedText;
        const html = WriterFormat.inline(editor.getFormattedText(start, end), plainText, format, enable);
        replaceRange(start, end, html, plainText.length);
        root[stateProperty] = enable;
    }

    function paragraphSelection() {
        if (editor.selectionEnd > editor.selectionStart)
            return { start: editor.selectionStart, end: editor.selectionEnd, text: editor.selectedText };

        const plainText = editor.getText(0, editor.length);
        let start = editor.cursorPosition;
        let end = start;
        while (start > 0 && !/[\r\n\u2029]/.test(plainText.charAt(start - 1)))
            --start;
        while (end < plainText.length && !/[\r\n\u2029]/.test(plainText.charAt(end)))
            ++end;
        return { start: start, end: end, text: plainText.slice(start, end) };
    }

    function applyBlockStyle(style) {
        const range = paragraphSelection();
        if (range.end <= range.start) {
            focusEditor();
            return;
        }
        const html = style === "bullet"
            ? WriterFormat.bulletList(editor.getFormattedText(range.start, range.end), range.text)
            : WriterFormat.block(editor.getFormattedText(range.start, range.end), range.text, style);
        replaceRange(range.start, range.end, html, range.text.length);
        blockStyle = style;
    }

    function applyAlignment(alignment) {
        const range = paragraphSelection();
        if (range.end <= range.start) {
            focusEditor();
            return;
        }
        const names = ["left", "center", "right"];
        const name = alignment === Text.AlignHCenter ? names[1] : alignment === Text.AlignRight ? names[2] : names[0];
        const html = WriterFormat.align(editor.getFormattedText(range.start, range.end), range.text, name);
        replaceRange(range.start, range.end, html, range.text.length);
        textAlignment = alignment;
    }

    function changeFontSize(direction) {
        const minimum = Styling.fontSize(0) / 2;
        const maximum = Styling.fontSize(0) * 4;
        const current = documentFontSize + direction * Styling.spacing(1);
        const size = Math.max(minimum, Math.min(maximum, current));
        if (editor.selectionEnd > editor.selectionStart) {
            const start = editor.selectionStart;
            const end = editor.selectionEnd;
            const plainText = editor.selectedText;
            const html = WriterFormat.fontSize(editor.getFormattedText(start, end), plainText, size);
            replaceRange(start, end, html, plainText.length);
        } else {
            documentFontSize = size;
            focusEditor();
        }
    }

    function executeCommand(command) {
        switch (command) {
        case "bold":
        case "italic":
        case "underline":
        case "strike":
            applyInlineFormat(command);
            break;
        case "h1":
        case "h2":
        case "body":
        case "bullet":
            applyBlockStyle(command);
            break;
        case "align-left":
            applyAlignment(Text.AlignLeft);
            break;
        case "align-center":
            applyAlignment(Text.AlignHCenter);
            break;
        case "align-right":
            applyAlignment(Text.AlignRight);
            break;
        case "size-down":
            changeFontSize(-1);
            break;
        case "size-up":
            changeFontSize(1);
            break;
        case "undo":
            editor.undo();
            focusEditor();
            break;
        case "redo":
            editor.redo();
            focusEditor();
            break;
        }
    }

    ColumnLayout {
        anchors.fill: parent
        spacing: Styling.spacing(12)

        FormatBar {
            id: toolbar
            Layout.fillWidth: true
            boldActive: root.boldActive
            italicActive: root.italicActive
            underlineActive: root.underlineActive
            strikeActive: root.strikeActive
            blockStyle: root.blockStyle
            textAlignment: root.textAlignment
            canUndo: editor.canUndo
            canRedo: editor.canRedo
            onCommandRequested: root.executeCommand(command)
        }

        Flickable {
            id: pageFlickable
            objectName: "writer-page-flickable"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: width
            contentHeight: pageContainer.height

            Item {
                id: pageContainer
                width: pageFlickable.width
                height: Math.max(pageFlickable.height, page.height + Styling.spacing(32))

                StyledRect {
                    id: page
                    objectName: "writer-page"
                    variant: "surface"
                    x: Math.round((parent.width - width) / 2)
                    y: Styling.spacing(16)
                    width: Math.min(820, Math.max(0, parent.width - Styling.spacing(32)))
                    height: Math.max(pageFlickable.height - Styling.spacing(32),
                        editor.implicitHeight + Styling.spacing(64))
                    radius: Styling.radius(0)
                    fillColor: Qt.alpha(Colors.surfaceContainerLow, 0.96)
                    border.width: Config.controlBorderWidth
                    border.color: Qt.alpha(Colors.surfaceTint, 0.24)

                    TextEdit {
                        id: editor
                        objectName: "writer-text-edit"
                        anchors {
                            left: parent.left
                            right: parent.right
                            top: parent.top
                            margins: Styling.spacing(32)
                        }
                        height: Math.max(implicitHeight, page.height - Styling.spacing(64))
                        textFormat: TextEdit.RichText
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        selectByKeyboard: true
                        persistentSelection: true
                        color: Colors.overSurface
                        selectionColor: Qt.alpha(Colors.primary, 0.38)
                        selectedTextColor: Colors.overSurface
                        font.family: Config.theme.font
                        font.pixelSize: root.documentFontSize
                        renderType: Text.NativeRendering
                        font.hintingPreference: Font.PreferFullHinting
                        Accessible.name: "Writer document"
                        onTextChanged: root.refreshStatus()
                    }

                    StyledText {
                        anchors {
                            left: parent.left
                            top: parent.top
                            margins: Styling.spacing(32)
                        }
                        visible: editor.length === 0 && !editor.activeFocus
                        text: "Start writing…"
                        color: Colors.overSurfaceVariant
                        font: editor.font
                    }
                }
            }
        }
    }

    Shortcut {
        sequence: "Ctrl+B"
        enabled: root.shortcutsEnabled
        onActivated: root.applyInlineFormat("bold")
    }
    Shortcut {
        sequence: "Ctrl+I"
        enabled: root.shortcutsEnabled
        onActivated: root.applyInlineFormat("italic")
    }
    Shortcut {
        sequence: "Ctrl+U"
        enabled: root.shortcutsEnabled
        onActivated: root.applyInlineFormat("underline")
    }
    Shortcut {
        sequence: "Ctrl+S"
        enabled: root.shortcutsEnabled
        onActivated: root.saveRequested()
    }

    Component.onCompleted: refreshStatus()
}
