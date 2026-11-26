pragma ComponentBehavior: Bound
import QtQuick
import qs.config
import QtQuick.Dialogs
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.modules.components
import qs.modules.theme

SettingsGroup {
    id: root
    objectName: "orbit-wallpaper-settings"
    title: "Orbit Wallpaper"
    property string settingsAnchor: "orbit-wallpaper"
    property var saved: null
    property var inFlight: ({})
    property var pending: ({})
    property bool checkedConnection: false
    readonly property string accent: pending.accent ?? inFlight.accent ?? saved?.accent ?? "#d71921"
    readonly property string wellAction: pending.wellAction ?? inFlight.wellAction ?? saved?.wellAction ?? ""
    readonly property bool renderControls: typeof saved?.renderMode === "string"
    readonly property string renderMode: setting("renderMode", "dither")

    // Latest value for a key: unsent edit, then in-flight edit, then saved.
    function setting(key, fallback) {
        return pending[key] ?? inFlight[key] ?? saved?.[key] ?? fallback;
    }
    readonly property var wellActions: [
        { label: "Animation only", value: "" },
        { label: "App launcher", value: "launcher" },
        ...Array.from(DesktopEntries.applications.values, app => ({
            label: app.name, value: "app:" + app.id
        })).sort((a, b) => a.label.localeCompare(b.label))
    ]

    function apply(patch): void {
        pending = Object.assign({}, pending, patch);
        exchange();
    }

    function exchange(): void {
        if (client.running)
            return;
        inFlight = pending;
        pending = {};
        const path = Quickshell.env("HOME") + "/.config/enclosure/orbit-wallpaper";
        client.command = ["qs", "ipc", "-p", path, "call", "settings", "appearance", JSON.stringify(inFlight)];
        client.running = true;
    }

    onVisibleChanged: if (visible) exchange()
    Component.onCompleted: if (visible) exchange()

    Timer {
        interval: 2500
        running: root.visible
        repeat: true
        onTriggered: root.exchange()
    }

    Process {
        id: client
        stdout: StdioCollector { id: response }
        onExited: code => {
            try {
                root.saved = code === 0 ? JSON.parse(response.text) : null;
            } catch (error) {
                root.saved = null;
            }
            root.checkedConnection = true;
            root.inFlight = {};
            if (Object.keys(root.pending).length)
                root.exchange();
        }
    }

    RowLayout {
        visible: typeof root.saved?.wellAction === "string"
        Layout.fillWidth: true
        StyledText { text: "Gravity well click"; Layout.fillWidth: true }
        SettingsComboBox {
            objectName: "orbit-well-action"
            Layout.preferredWidth: 240
            Accessible.name: "Gravity well click"
            model: root.wellActions
            textRole: "label"
            valueRole: "value"
            currentIndex: root.wellActions.findIndex(action => action.value === root.wellAction)
            onActivated: index => root.apply({wellAction: root.wellActions[index].value})
        }
    }

    component Choice: RowLayout {
        id: choice
        required property string label
        required property string key
        required property var options
        Layout.fillWidth: true
        StyledText { text: choice.label; Layout.fillWidth: true }
        Repeater {
            model: choice.options
            delegate: SettingsButton {
                required property var modelData
                objectName: "orbit-" + choice.key + "-" + modelData.value
                text: modelData.label
                Accessible.name: choice.label + ", " + text
                checked: root.setting(choice.key, "") === modelData.value
                onClicked: root.apply({[choice.key]: modelData.value})
            }
        }
    }

    component Amount: ColumnLayout {
        id: amount
        required property string label
        required property string key
        required property real minimum
        required property real maximum
        required property real fallback
        property int decimals: 2
        readonly property real configValue: root.setting(key, fallback)
        property bool ready: false
        Layout.fillWidth: true
        spacing: 2
        function fraction() { return (configValue - minimum) / (maximum - minimum); }
        onConfigValueChanged: if (!control.pressed) { ready = false; control.value = fraction(); ready = true; }
        Component.onCompleted: { control.value = fraction(); ready = true; }
        RowLayout {
            Layout.fillWidth: true
            StyledText { text: amount.label; Layout.fillWidth: true }
            StyledText {
                text: Number(amount.minimum + control.value * (amount.maximum - amount.minimum)).toFixed(amount.decimals)
                color: Colors.overSurfaceVariant
            }
        }
        StyledSlider {
            id: control
            objectName: "orbit-" + amount.key
            scroll: false
            tooltip: false
            Layout.fillWidth: true
            Layout.preferredHeight: 26
            stepSize: 0.01
            snapMode: "always"
            smoothDrag: false
            onValueChanged: {
                const real = amount.minimum + value * (amount.maximum - amount.minimum);
                if (amount.ready && Math.abs(real - amount.configValue) > 0.005)
                    root.apply({[amount.key]: Number(real.toFixed(amount.decimals))});
            }
        }
    }

    Choice {
        visible: root.renderControls
        label: "Render style"
        key: "renderMode"
        options: [{value: "dither", label: "Dither"}, {value: "cmyk", label: "CMYK halftone"}]
    }

    ColumnLayout {
        objectName: "orbit-halftone-controls"
        visible: root.renderControls && root.renderMode === "cmyk"
        Layout.fillWidth: true
        spacing: Styling.spacing(6)
        Choice {
            label: "Dot sampling"
            key: "halftoneSampling"
            options: [{value: "center", label: "Dot centre"}, {value: "pixel", label: "Per pixel"}]
        }
        SettingsToggleRow {
            objectName: "orbit-halftoneOverlap"
            label: "Overlapping dots"
            description: "Dots may grow into neighbouring cells"
            checked: root.setting("halftoneOverlap", true)
            onToggled: checked => root.apply({halftoneOverlap: checked})
        }
        Amount { label: "Gooeyness"; key: "halftoneGooeyness"; minimum: 0; maximum: 1; fallback: 0 }
        Amount { label: "Dot size"; key: "halftoneDotSize"; minimum: 4; maximum: 32; fallback: 12; decimals: 1 }
        Amount { label: "Tone smoothing"; key: "halftoneSmoothing"; minimum: 0; maximum: 1; fallback: 1 }
        Amount { label: "Softness"; key: "halftoneSoftness"; minimum: 0; maximum: 1; fallback: 0.5 }
        Amount { label: "Grid noise"; key: "halftoneGridNoise"; minimum: 0; maximum: 1; fallback: 0 }
        Amount { label: "Contrast"; key: "halftoneContrast"; minimum: 0; maximum: 2; fallback: 1 }
        Amount { label: "Grain"; key: "halftoneGrain"; minimum: 0; maximum: 1; fallback: 0 }
        Amount { label: "Grain overlay"; key: "halftoneGrainOverlay"; minimum: 0; maximum: 1; fallback: 0 }
        Choice {
            label: "Paper"
            key: "halftoneStock"
            options: [{value: "vivid", label: "Vivid"}, {value: "light", label: "Light print"}, {value: "dark", label: "Dark print"}]
        }
        Choice {
            label: "Inks"
            key: "halftoneInks"
            options: [{value: "press", label: "Press"}, {value: "digital", label: "Digital"}]
        }
    }

    ColorDialog {
        id: picker
        objectName: "orbit-picker"
        title: "Gravity well accent"
        onAccepted: root.apply({accent: String(selectedColor)})
    }

    StyledText {
        visible: root.checkedConnection && !root.saved
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: "The Orbit live wallpaper service is unavailable."
    }

    RowLayout {
        visible: !!root.saved
        Layout.fillWidth: true
        StyledText { text: "Gravity well accent"; Layout.fillWidth: true }
        Rectangle {
            implicitWidth: 24
            implicitHeight: 24
            radius: Styling.radius(-4)
            color: root.accent
            border.width: Config.controlBorderWidth
            border.color: Colors.outline
        }
        SettingsButton {
            objectName: "orbit-accent"
            text: root.accent.toUpperCase()
            Accessible.name: "Choose gravity well accent color"
            onClicked: {
                picker.selectedColor = root.accent;
                picker.open();
            }
        }
    }
}
