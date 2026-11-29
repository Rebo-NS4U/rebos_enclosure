import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.theme
import "SheetFormulas.js" as Formulas

ColumnLayout {
    id: root

    property string filePath: ""
    property string statusText: ""

    signal statusChanged(string text)

    property var cells: ({"A1": "", "B1": "", "C1": ""})
    property int selectedColumn: 0
    property int selectedRow: 0

    readonly property int columnCount: 26
    readonly property int rowCount: 100

    spacing: Styling.spacing(8)

    function newDocument() {
        root.cells = {};
        root.selectedColumn = 0;
        root.selectedRow = 0;
        updateStatus();
    }

    function cellId(column, row) {
        return String.fromCharCode(65 + column) + (row + 1);
    }

    function getCell(id) {
        return root.cells[id] || "";
    }

    function setCell(id, value) {
        const next = {};
        for (const k in root.cells) next[k] = root.cells[k];
        if (value === "") {
            delete next[id];
        } else {
            next[id] = value;
        }
        root.cells = next;
        updateStatus();
    }

    function evaluatedValue(id) {
        const raw = getCell(id);
        if (raw.startsWith("=")) {
            const result = Formulas.evaluate(root.cells, raw);
            return result;
        }
        const num = Number(raw);
        return raw === "" ? "" : (isNaN(num) ? raw : num);
    }

    function updateStatus() {
        let filled = 0;
        for (const k in root.cells) if (root.cells[k] !== "") filled++;
        root.statusText = filled + " cells";
        root.statusChanged(root.statusText);
    }

    function csvContent() {
        const rows = [];
        for (let r = 0; r < root.rowCount; ++r) {
            const cols = [];
            for (let c = 0; c < root.columnCount; ++c) {
                let value = getCell(cellId(c, r));
                if (/[",\n\r]/.test(value))
                    value = '"' + value.replace(/"/g, '""') + '"';
                cols.push(value);
            }
            rows.push(cols.join(","));
        }
        return rows.join("\n");
    }

    function loadCsv(text) {
        const next = {};
        const lines = String(text || "").split("\n");
        for (let r = 0; r < lines.length; ++r) {
            const cells = lines[r].split(",");
            for (let c = 0; c < cells.length; ++c) {
                let value = cells[c];
                if (value.startsWith('"') && value.endsWith('"'))
                    value = value.slice(1, -1).replace(/""/g, '"');
                if (value !== "")
                    next[cellId(c, r)] = value;
            }
        }
        root.cells = next;
        root.selectedColumn = 0;
        root.selectedRow = 0;
        updateStatus();
    }

    RowLayout {
        spacing: Styling.spacing(8)
        StyledText { text: "Formula:" }
        ThemeTextField {
            id: formulaBar
            Layout.fillWidth: true
            text: getCell(cellId(root.selectedColumn, root.selectedRow))
            onEditingFinished: setCell(cellId(root.selectedColumn, root.selectedRow), text)
        }
    }

    StyledRect {
        Layout.fillWidth: true
        Layout.fillHeight: true
        variant: "surface"
        radius: Styling.radius(0)

        Flickable {
            id: flick
            anchors.fill: parent
            anchors.margins: Styling.spacing(8)
            contentWidth: grid.width
            contentHeight: grid.height
            clip: true

            Column {
                id: grid
                spacing: 0

                Row {
                    spacing: 0
                    Rectangle {
                        width: Styling.spacing(48)
                        height: Styling.spacing(28)
                        color: Colors.surfaceContainer
                    }
                    Repeater {
                        model: root.columnCount
                        Rectangle {
                            required property int index
                            width: Styling.spacing(72)
                            height: Styling.spacing(28)
                            color: Colors.surfaceContainer
                            border.width: 1
                            border.color: Qt.alpha(Colors.outline, 0.2)
                            Text {
                                anchors.centerIn: parent
                                text: String.fromCharCode(65 + index)
                                color: Colors.overSurface
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(-1)
                            }
                        }
                    }
                }

                Repeater {
                    model: root.rowCount
                    Row {
                        id: rowItem
                        required property int index
                        spacing: 0
                        Rectangle {
                            width: Styling.spacing(48)
                            height: Styling.spacing(28)
                            color: Colors.surfaceContainer
                            border.width: 1
                            border.color: Qt.alpha(Colors.outline, 0.2)
                            Text {
                                anchors.centerIn: parent
                                text: rowItem.index + 1
                                color: Colors.overSurface
                                font.family: Config.theme.font
                                font.pixelSize: Styling.fontSize(-1)
                            }
                        }
                        Repeater {
                            model: root.columnCount
                            Rectangle {
                                id: cellRect
                                required property int index
                                width: Styling.spacing(72)
                                height: Styling.spacing(28)
                                color: root.selectedColumn === index && root.selectedRow === rowItem.index
                                       ? Qt.alpha(Colors.primary, 0.18)
                                       : (root.selectedColumn === index || root.selectedRow === rowItem.index
                                          ? Qt.alpha(Colors.primary, 0.06)
                                          : Colors.surface)
                                border.width: root.selectedColumn === index && root.selectedRow === rowItem.index ? 2 : 1
                                border.color: root.selectedColumn === index && root.selectedRow === rowItem.index
                                              ? Colors.primary
                                              : Qt.alpha(Colors.outline, 0.2)

                                readonly property int columnIndex: index
                                readonly property int rowIndex: rowItem.index
                                readonly property string cellIdentifier: cellId(columnIndex, rowIndex)

                                TextInput {
                                    id: cellInput
                                    anchors.fill: parent
                                    anchors.margins: Styling.spacing(2)
                                    text: getCell(cellIdentifier)
                                    color: Colors.overSurface
                                    font.family: Config.theme.font
                                    font.pixelSize: Styling.fontSize(-2)
                                    horizontalAlignment: TextInput.AlignRight
                                    verticalAlignment: TextInput.AlignVCenter
                                    selectByMouse: true
                                    activeFocusOnTab: true

                                    onEditingFinished: {
                                        setCell(cellIdentifier, text);
                                    }
                                    onActiveFocusChanged: {
                                        if (activeFocus) {
                                            root.selectedColumn = cellRect.columnIndex;
                                            root.selectedRow = cellRect.rowIndex;
                                            formulaBar.text = getCell(cellIdentifier);
                                        }
                                    }
                                    Keys.onReturnPressed: {
                                        setCell(cellIdentifier, text);
                                        if (root.selectedRow < root.rowCount - 1) root.selectedRow++;
                                    }
                                    Keys.onTabPressed: {
                                        setCell(cellIdentifier, text);
                                        if (root.selectedColumn < root.columnCount - 1) root.selectedColumn++;
                                    }
                                }

                                Text {
                                    anchors.fill: parent
                                    anchors.margins: Styling.spacing(2)
                                    text: evaluatedValue(cellIdentifier)
                                    color: Colors.overSurface
                                    font.family: Config.theme.font
                                    font.pixelSize: Styling.fontSize(-2)
                                    horizontalAlignment: Text.AlignRight
                                    verticalAlignment: Text.AlignVCenter
                                    visible: !cellInput.activeFocus
                                    elide: Text.ElideRight
                                }

                                MouseArea {
                                    anchors.fill: parent
                                    visible: !cellInput.activeFocus
                                    onClicked: {
                                        root.selectedColumn = cellRect.columnIndex;
                                        root.selectedRow = cellRect.rowIndex;
                                        cellInput.forceActiveFocus();
                                        cellInput.selectAll();
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
