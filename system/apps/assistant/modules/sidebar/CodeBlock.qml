import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.theme
import qs.config
import qs.modules.components

ColumnLayout {
    id: root
    property string code: ""
    property string language: "txt"
    property alias implicitWidth: root.width

    spacing: 0

    // Repository { id: highlightRepo }

    // Header
    StyledRect {
        Layout.fillWidth: true
        Layout.preferredHeight: 32
        variant: "surface"
        topLeftRadius: Styling.radius(4)
        topRightRadius: Styling.radius(4)
        bottomLeftRadius: 0
        bottomRightRadius: 0

        // Flatten bottom corners to join with code area
        // Note: StyledRect doesn't support individual corner radius easily via variant.
        // We rely on visual stacking.

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 8
            spacing: 8

            Text {
                renderType: Text.NativeRendering
                font.hintingPreference: Font.PreferFullHinting
                text: root.language || "text"
                color: Colors.outline
                font.family: Config.theme.font
                font.pixelSize: 12
                font.weight: Font.Bold
            }

            Item {
                Layout.fillWidth: true
            }

            Button {
                Layout.preferredWidth: 24
                Layout.preferredHeight: 24
                flat: true
                padding: 0

                contentItem: Text {
                    text: Icons.copy
                    font.family: Icons.font
                    color: parent.hovered ? Styling.srItem("overprimary") : Colors.outline
                    font.pixelSize: 14
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }

                background: null

                onClicked: {
                    // wl-copy only sets the clipboard at stdin EOF, which Process.write never sends; pass text as an argument.
                    let p = Qt.createQmlObject('import Quickshell; import Quickshell.Io; Process {}', parent);
                    p.command = ["wl-copy", "--", root.code];
                    p.onExited.connect(() => p.destroy());
                    p.running = true;
                    // Optional: Show "Copied" feedback
                    copyFeedback.visible = true;
                    copyFeedbackTimer.restart();
                }

                Text {
                    renderType: Text.NativeRendering
                    font.hintingPreference: Font.PreferFullHinting
                    id: copyFeedback
                    text: "Copied!"
                    font.family: Config.theme.font
                    font.pixelSize: 10
                    color: Colors.success
                    visible: false
                    anchors.right: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.rightMargin: 4

                    Timer {
                        id: copyFeedbackTimer
                        interval: 2000
                        onTriggered: copyFeedback.visible = false
                    }
                }
            }
        }
    }

    // Code Area
    StyledRect {
        Layout.fillWidth: true
        implicitHeight: codeText.contentHeight + 16
        variant: "internalbg"
        topLeftRadius: 0
        topRightRadius: 0
        bottomLeftRadius: Styling.radius(4)
        bottomRightRadius: Styling.radius(4)

        // Overlap slightly to hide top radius if needed, or just keep as separate blocks

        TextEdit {
            renderType: Text.NativeRendering
            font.hintingPreference: Font.PreferFullHinting
            id: codeText
            readonly property string highlightLanguage: root.language
            anchors.fill: parent
            anchors.margins: 8
            text: root.code
            font.family: "Monospace"
            font.pixelSize: 13
            color: Colors.overSurface
            readOnly: true
            selectByMouse: true
            wrapMode: TextEdit.Wrap
            textFormat: TextEdit.PlainText

            Component.onCompleted: {
                // Highlighting is optional; a missing KDE module must not stop the shell.
                try {
                    Qt.createQmlObject(`
                        import QtQuick
                        import org.kde.syntaxhighlighting
                        SyntaxHighlighter {
                            // Bind the editor explicitly: SyntaxHighlighter is not a visual child.
                            // Its parent binding can become null during creation or teardown.
                            textEdit: codeText
                            repository: Repository
                            definition: Repository.definitionForName(codeText.highlightLanguage)
                            theme: Repository.theme("Breeze Dark")
                        }
                    `, codeText, "OptionalCodeHighlighter");
                } catch (error) {
                    console.warn("Code highlighting unavailable: " + error.message);
                }
            }
        }
    }
}
