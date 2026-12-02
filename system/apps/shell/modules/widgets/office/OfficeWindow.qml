import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Wayland._BackgroundEffect
import qs.config
import qs.modules.components
import qs.modules.theme

FloatingWindow {
    id: root

    title: "rebos_shell Office"
    implicitWidth: 1100
    implicitHeight: 760
    minimumSize: Qt.size(640, 480)
    color: "transparent"
    visible: false

    property int currentApp: 0 // 0 = Writer, 1 = Sheets, 2 = Slides
    property string currentPath: ""
    property string statusText: currentApp === 0 ? writerEditor.statusText
        : currentApp === 1 ? sheetsEditor.statusText : slidesEditor.statusText

    signal newRequested()
    signal openRequested()
    signal saveRequested()
    signal saveAsRequested()
    signal exportRequested()

    onClosed: root.visible = false

    BackgroundEffect.blurRegion: BlurRegion { target: surface }

    function resolvePath(path) {
        if (!path) return "";
        if (path.startsWith("~/"))
            return Quickshell.env("HOME") + path.slice(1);
        return path;
    }

    function setStatus(text) {
        root.statusText = text;
    }

    onNewRequested: {
        if (root.currentApp === 0) writerEditor.newDocument();
        else if (root.currentApp === 1) sheetsEditor.newDocument();
        else slidesEditor.newDocument();
        root.currentPath = "";
    }

    onOpenRequested: {
        const path = resolvePath(root.currentPath);
        if (!path) { setStatus("No path set"); return; }
        if (root.currentApp === 0) {
            if (/\.(txt|md)$/i.test(path)) {
                fileReader.load(path, "text");
            } else {
                fileReader.load(path, "html");
            }
        } else if (root.currentApp === 1) {
            fileReader.load(path, "text");
        } else {
            fileReader.load(path, "text");
        }
    }

    onSaveRequested: root.saveTo(root.currentPath)
    onSaveAsRequested: root.saveTo(root.currentPath)

    function saveTo(path) {
        const resolved = resolvePath(path);
        if (!resolved) { setStatus("No path set"); return; }
        if (root.currentApp === 0) {
            if (/\.(txt|md)$/i.test(resolved)) {
                fileWriter.save(resolved, writerEditor.plainContent());
            } else {
                fileWriter.save(resolved, writerEditor.htmlContent());
            }
        } else if (root.currentApp === 1) {
            fileWriter.save(resolved, sheetsEditor.csvContent());
        } else {
            fileWriter.save(resolved, slidesEditor.jsonContent());
        }
    }

    onExportRequested: {
        const path = resolvePath(root.currentPath);
        if (!path) { setStatus("No path set"); return; }
        let tempPath = "";
        let outPath = "";
        let mode = "";
        if (root.currentApp === 0) {
            if (/\.docx$/i.test(path)) { mode = "docx"; outPath = path; }
            else if (/\.odt$/i.test(path)) { mode = "odt"; outPath = path; }
            else { setStatus("Export: use .docx or .odt extension"); return; }
            tempPath = Quickshell.cachePath("office_export.html");
            fileWriter.save(tempPath, writerEditor.htmlContent());
        } else if (root.currentApp === 1) {
            if (/\.xlsx$/i.test(path)) { mode = "xlsx"; outPath = path; }
            else { setStatus("Export: use .xlsx extension"); return; }
            tempPath = Quickshell.cachePath("office_export.csv");
            fileWriter.save(tempPath, sheetsEditor.csvContent());
        } else {
            if (/\.pptx$/i.test(path)) { mode = "pptx"; outPath = path; }
            else { setStatus("Export: use .pptx extension"); return; }
            tempPath = Quickshell.cachePath("office_export.json");
            fileWriter.save(tempPath, slidesEditor.jsonContent());
        }
        exportProcess.command = ["python3", Qt.resolvedUrl("scripts/office_convert.py").toString().replace(/^file:\/\//, ""), mode, tempPath, outPath];
        exportProcess.running = true;
    }

    FileView {
        id: fileReader
        property string mode: "text"
        function load(path, modeName) {
            mode = modeName;
            fileReader.path = path;
            fileReader.reload();
        }
        onLoaded: {
            if (mode === "html") writerEditor.loadHtml(text());
            else if (root.currentApp === 1) sheetsEditor.loadCsv(text());
            else slidesEditor.loadJson(text());
            setStatus("Opened " + path);
        }
        onLoadFailed: setStatus("Could not open " + path)
    }

    FileView {
        id: fileWriter
        function save(path, content) {
            fileWriter.path = path;
            fileWriter.setText(content);
        }
        onSaved: setStatus("Saved " + path)
        onSaveFailed: setStatus("Could not save " + path)
    }

    Process {
        id: exportProcess
        stdinEnabled: false
        onExited: code => {
            if (code === 0) setStatus("Exported " + command[command.length - 1]);
            else setStatus("Export failed");
        }
    }

    StyledRect {
        id: surface
        anchors.fill: parent
        variant: "bg"
        radius: Styling.radius(0)
        border.width: Config.controlBorderWidth
        border.color: Qt.alpha(Colors.outline, 0.3)

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Styling.spacing(16)
            spacing: Styling.spacing(12)

            RowLayout {
                spacing: Styling.spacing(8)

                Repeater {
                    model: ["Writer", "Sheets", "Slides"]
                    ThemeButton {
                        required property int index
                        required property string modelData
                        text: modelData
                        checkable: true
                        checked: root.currentApp === index
                        onClicked: root.currentApp = index
                    }
                }

                Item { Layout.fillWidth: true }

                ThemeButton { text: "New"; onClicked: root.newRequested() }
                ThemeButton { text: "Open"; onClicked: root.openRequested() }
                ThemeButton { text: "Save"; onClicked: root.saveRequested() }
                ThemeButton { text: "Save As"; onClicked: root.saveAsRequested() }
                ThemeButton { text: "Export"; onClicked: root.exportRequested() }
            }

            RowLayout {
                spacing: Styling.spacing(8)
                StyledText { text: "Path:" }
                ThemeTextField {
                    id: pathField
                    Layout.fillWidth: true
                    text: root.currentPath
                    placeholderText: "~/Documents/document"
                    onEditingFinished: root.currentPath = text
                }
                ThemeButton { text: "Go"; onClicked: root.openRequested() }
            }

            StackLayout {
                id: editorStack
                Layout.fillWidth: true
                Layout.fillHeight: true
                currentIndex: root.currentApp

                WriterEditor {
                    id: writerEditor
                    objectName: "writer-editor"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    shortcutsEnabled: root.visible && root.currentApp === 0
                    onSaveRequested: root.saveRequested()
                }
                SheetsEditor {
                    id: sheetsEditor
                    objectName: "sheets-editor"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
                SlidesEditor {
                    id: slidesEditor
                    objectName: "slides-editor"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                }
            }

            StyledText {
                text: root.statusText
                visible: root.statusText !== ""
                color: Colors.overSurfaceVariant
            }
        }
    }
}
