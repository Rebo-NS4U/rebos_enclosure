import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.modules.components
import qs.modules.theme

RowLayout {
    id: root

    spacing: Styling.spacing(6)

    signal boldRequested()
    signal italicRequested()
    signal underlineRequested()
    signal strikeRequested()
    signal heading1Requested()
    signal heading2Requested()
    signal bodyRequested()
    signal bulletRequested()
    signal alignLeftRequested()
    signal alignCenterRequested()
    signal alignRightRequested()
    signal fontSizeUpRequested()
    signal fontSizeDownRequested()
    signal undoRequested()
    signal redoRequested()

    ThemeButton {
        text: "B"
        font.bold: true
        onClicked: root.boldRequested()
        Accessible.name: "Bold"
    }
    ThemeButton {
        text: "I"
        font.italic: true
        onClicked: root.italicRequested()
        Accessible.name: "Italic"
    }
    ThemeButton {
        text: "U"
        font.underline: true
        onClicked: root.underlineRequested()
        Accessible.name: "Underline"
    }
    ThemeButton {
        text: "S"
        font.strikeout: true
        onClicked: root.strikeRequested()
        Accessible.name: "Strike"
    }

    Separator { Layout.fillHeight: true }

    ThemeButton {
        text: "H1"
        onClicked: root.heading1Requested()
        Accessible.name: "Heading 1"
    }
    ThemeButton {
        text: "H2"
        onClicked: root.heading2Requested()
        Accessible.name: "Heading 2"
    }
    ThemeButton {
        text: "Body"
        onClicked: root.bodyRequested()
        Accessible.name: "Body"
    }

    Separator { Layout.fillHeight: true }

    ThemeButton {
        text: "• List"
        onClicked: root.bulletRequested()
        Accessible.name: "Bullet list"
    }

    Separator { Layout.fillHeight: true }

    ThemeButton {
        text: "Left"
        onClicked: root.alignLeftRequested()
        Accessible.name: "Align left"
    }
    ThemeButton {
        text: "Center"
        onClicked: root.alignCenterRequested()
        Accessible.name: "Align center"
    }
    ThemeButton {
        text: "Right"
        onClicked: root.alignRightRequested()
        Accessible.name: "Align right"
    }

    Separator { Layout.fillHeight: true }

    ThemeButton {
        text: "A+"
        onClicked: root.fontSizeUpRequested()
        Accessible.name: "Increase font size"
    }
    ThemeButton {
        text: "A-"
        onClicked: root.fontSizeDownRequested()
        Accessible.name: "Decrease font size"
    }

    Separator { Layout.fillHeight: true }

    ThemeButton {
        text: "Undo"
        onClicked: root.undoRequested()
        Accessible.name: "Undo"
    }
    ThemeButton {
        text: "Redo"
        onClicked: root.redoRequested()
        Accessible.name: "Redo"
    }
}
