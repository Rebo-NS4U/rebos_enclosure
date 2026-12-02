import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.components
import qs.modules.theme

StyledRect {
    id: root
    objectName: "writer-format-bar"
    variant: "pane"
    radius: Styling.radius(0)

    property bool boldActive: false
    property bool italicActive: false
    property bool underlineActive: false
    property bool strikeActive: false
    property string blockStyle: "body"
    property int textAlignment: Text.AlignLeft
    property bool canUndo: false
    property bool canRedo: false

    signal commandRequested(string command)

    implicitHeight: controls.implicitHeight + Styling.spacing(16)

    Flow {
        id: controls
        anchors {
            left: parent.left
            right: parent.right
            top: parent.top
            margins: Styling.spacing(8)
        }
        spacing: Styling.spacing(6)

        ThemeButton {
            objectName: "writer-format-bold"
            text: "B"
            font.bold: true
            checkable: true
            checked: root.boldActive
            Accessible.name: "Bold"
            onClicked: root.commandRequested("bold")
            StyledToolTip { show: parent.hovered; tooltipText: "Bold"; description: "Ctrl+B" }
        }
        ThemeButton {
            objectName: "writer-format-italic"
            text: "I"
            font.italic: true
            checkable: true
            checked: root.italicActive
            Accessible.name: "Italic"
            onClicked: root.commandRequested("italic")
            StyledToolTip { show: parent.hovered; tooltipText: "Italic"; description: "Ctrl+I" }
        }
        ThemeButton {
            objectName: "writer-format-underline"
            text: "U"
            font.underline: true
            checkable: true
            checked: root.underlineActive
            Accessible.name: "Underline"
            onClicked: root.commandRequested("underline")
            StyledToolTip { show: parent.hovered; tooltipText: "Underline"; description: "Ctrl+U" }
        }
        ThemeButton {
            objectName: "writer-format-strike"
            text: "S"
            font.strikeout: true
            checkable: true
            checked: root.strikeActive
            Accessible.name: "Strikethrough"
            onClicked: root.commandRequested("strike")
            StyledToolTip { show: parent.hovered; tooltipText: "Strikethrough" }
        }

        ThemeButton {
            objectName: "writer-format-h1"
            text: "H1"
            checkable: true
            checked: root.blockStyle === "h1"
            Accessible.name: "Heading 1"
            onClicked: root.commandRequested("h1")
            StyledToolTip { show: parent.hovered; tooltipText: "Heading 1" }
        }
        ThemeButton {
            objectName: "writer-format-h2"
            text: "H2"
            checkable: true
            checked: root.blockStyle === "h2"
            Accessible.name: "Heading 2"
            onClicked: root.commandRequested("h2")
            StyledToolTip { show: parent.hovered; tooltipText: "Heading 2" }
        }
        ThemeButton {
            objectName: "writer-format-body"
            text: "Body"
            checkable: true
            checked: root.blockStyle === "body"
            onClicked: root.commandRequested("body")
            StyledToolTip { show: parent.hovered; tooltipText: "Body text" }
        }
        ThemeButton {
            objectName: "writer-format-bullet"
            text: "• List"
            checkable: true
            checked: root.blockStyle === "bullet"
            Accessible.name: "Bullet list"
            onClicked: root.commandRequested("bullet")
            StyledToolTip { show: parent.hovered; tooltipText: "Bullet list" }
        }

        ThemeButton {
            objectName: "writer-format-align-left"
            text: "Left"
            checkable: true
            checked: root.textAlignment === Text.AlignLeft
            Accessible.name: "Align left"
            onClicked: root.commandRequested("align-left")
            StyledToolTip { show: parent.hovered; tooltipText: "Align left" }
        }
        ThemeButton {
            objectName: "writer-format-align-center"
            text: "Center"
            checkable: true
            checked: root.textAlignment === Text.AlignHCenter
            Accessible.name: "Align center"
            onClicked: root.commandRequested("align-center")
            StyledToolTip { show: parent.hovered; tooltipText: "Align center" }
        }
        ThemeButton {
            objectName: "writer-format-align-right"
            text: "Right"
            checkable: true
            checked: root.textAlignment === Text.AlignRight
            Accessible.name: "Align right"
            onClicked: root.commandRequested("align-right")
            StyledToolTip { show: parent.hovered; tooltipText: "Align right" }
        }

        ThemeButton {
            objectName: "writer-format-size-down"
            text: "A−"
            Accessible.name: "Decrease font size"
            onClicked: root.commandRequested("size-down")
            StyledToolTip { show: parent.hovered; tooltipText: "Decrease font size" }
        }
        ThemeButton {
            objectName: "writer-format-size-up"
            text: "A+"
            Accessible.name: "Increase font size"
            onClicked: root.commandRequested("size-up")
            StyledToolTip { show: parent.hovered; tooltipText: "Increase font size" }
        }

        ThemeButton {
            objectName: "writer-format-undo"
            text: "Undo"
            enabled: root.canUndo
            onClicked: root.commandRequested("undo")
            StyledToolTip { show: parent.hovered; tooltipText: "Undo"; description: "Ctrl+Z" }
        }
        ThemeButton {
            objectName: "writer-format-redo"
            text: "Redo"
            enabled: root.canRedo
            onClicked: root.commandRequested("redo")
            StyledToolTip { show: parent.hovered; tooltipText: "Redo"; description: "Ctrl+Shift+Z" }
        }
    }
}
