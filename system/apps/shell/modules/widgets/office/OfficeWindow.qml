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
