pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.theme

SettingsGroup {
    id: root
    title: "Halftone print"
    description: "CMYK dot screen for the Halftone Press style"

    component ChoicePicker: ColumnLayout {
        id: picker
        required property string label
        required property string setting
        required property var options
        required property string objectNamePrefix
        Layout.fillWidth: true

        StyledText { text: picker.label }
        Flow {
            Layout.fillWidth: true
            spacing: Styling.spacing(6)
            Repeater {
                model: picker.options
                delegate: SettingsButton {
                    required property var modelData
                    objectName: picker.objectNamePrefix + "-" + modelData.value
                    text: modelData.label
                    Accessible.name: picker.label + ", " + text
                    checked: Config.theme[picker.setting] === modelData.value
                    onClicked: Config.theme[picker.setting] = modelData.value
                }
            }
        }
    }

    component ParamSlider: ColumnLayout {
        Layout.fillWidth: true
        required property string label
        required property real minimum
        required property real maximum
        property real configValue: 0
        signal changed(real value)
        property bool ready: false
        spacing: 2

        function sliderForConfig() {
            return maximum > minimum ? (configValue - minimum) / (maximum - minimum) : 0;
        }
        onConfigValueChanged: {
            const wasReady = ready; ready = false; control.value = sliderForConfig(); ready = wasReady;
        }
        Component.onCompleted: { control.value = sliderForConfig(); ready = true; }

        RowLayout {
            Layout.fillWidth: true
            StyledText {
                text: label
                Layout.fillWidth: true
                color: Colors.overSurfaceVariant
                font.pixelSize: Styling.fontSize(-1)
            }
            StyledText {
                text: Number(minimum + control.value * (maximum - minimum)).toFixed(2)
                Layout.preferredWidth: 42
                horizontalAlignment: Text.AlignRight
                color: Colors.overSurfaceVariant
                font.pixelSize: Styling.fontSize(-1)
            }
        }
        StyledSlider {
            id: control
            scroll: false
            tooltip: false
            Layout.fillWidth: true
            Layout.preferredHeight: 26
            stepSize: 0.01
            snapMode: "always"
            smoothDrag: false
            onValueChanged: {
                const real = minimum + value * (maximum - minimum);
                if (ready && Math.abs(real - configValue) > 0.005) changed(real);
            }
        }
    }

    SettingsToggleRow {
        Layout.fillWidth: true
        objectName: "cmyk-follow-wallpaper"
        label: "Match Orbit wallpaper"
        description: "Print with the live wallpaper's halftone settings"
        checked: Config.theme.cmykFollowWallpaper
        onToggled: checked => {
            Config.theme.cmykFollowWallpaper = checked;
        }
    }

    StyledText {
        objectName: "cmyk-follow-note"
        visible: Config.theme.cmykFollowWallpaper
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        color: Colors.overSurfaceVariant
        font.pixelSize: Styling.fontSize(-1)
        text: HalftonePrint.wallpaperLoaded ? "Using the Orbit wallpaper's dot size, softness, inks and paper. Change them under Wallpaper." : "Orbit wallpaper settings not found; using the values below."
    }

    ChoicePicker {
        visible: !HalftonePrint.following
        label: "Dot sampling"
        setting: "cmykSampling"
        objectNamePrefix: "cmyk-sampling"
        options: [{value: "center", label: "Dot centre"}, {value: "pixel", label: "Per pixel"}]
    }

    SettingsToggleRow {
        Layout.fillWidth: true
        visible: !HalftonePrint.following
        label: "Overlapping dots"
        description: "Dots may grow into neighbouring cells"
        checked: Config.theme.cmykOverlap
        onToggled: checked => {
            Config.theme.cmykOverlap = checked;
        }
    }

    ParamSlider {
        visible: !HalftonePrint.following
        label: "Gooeyness"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGooeyness
        onChanged: value => { Config.theme.cmykGooeyness = value; }
    }
    ParamSlider {
        visible: !HalftonePrint.following
        label: "Dot size"
        minimum: 4
        maximum: 32
        configValue: Config.theme.cmykDotSize
        onChanged: value => { Config.theme.cmykDotSize = value; }
    }
    ParamSlider {
        visible: !HalftonePrint.following
        label: "Grid noise"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGridNoise
        onChanged: value => { Config.theme.cmykGridNoise = value; }
    }
    ParamSlider {
        visible: !HalftonePrint.following
        label: "Softness"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykSoftness
        onChanged: value => { Config.theme.cmykSoftness = value; }
    }
    ParamSlider {
        visible: !HalftonePrint.following
        label: "Contrast"
        minimum: 0.5
        maximum: 2
        configValue: Config.theme.cmykContrast
        onChanged: value => { Config.theme.cmykContrast = value; }
    }
    ParamSlider {
        label: "Print strength"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykStrength
        onChanged: value => { Config.theme.cmykStrength = value; }
    }

    ChoicePicker {
        visible: !HalftonePrint.following
        label: "Inks"
        setting: "cmykInks"
        objectNamePrefix: "cmyk-inks"
        options: [{value: "press", label: "Press"}, {value: "digital", label: "Digital"}]
    }

    ChoicePicker {
        visible: !HalftonePrint.following
        label: "Paper"
        setting: "cmykStock"
        objectNamePrefix: "cmyk-stock"
        options: [{value: "dark", label: "Dark print"}, {value: "light", label: "Light print"}, {value: "vivid", label: "Vivid"}]
    }

    ParamSlider {
        visible: !HalftonePrint.following
        label: "Grain"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGrain
        onChanged: value => { Config.theme.cmykGrain = value; }
    }
    ParamSlider {
        visible: !HalftonePrint.following
        label: "Grain overlay"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGrainOverlay
        onChanged: value => { Config.theme.cmykGrainOverlay = value; }
    }

    StyledText {
        text: "Per-ink gain"
        font.bold: true
        Layout.topMargin: Styling.spacing(4)
    }
    ParamSlider {
        label: "Cyan"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGainC
        onChanged: value => { Config.theme.cmykGainC = value; }
    }
    ParamSlider {
        label: "Magenta"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGainM
        onChanged: value => { Config.theme.cmykGainM = value; }
    }
    ParamSlider {
        label: "Yellow"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGainY
        onChanged: value => { Config.theme.cmykGainY = value; }
    }
    ParamSlider {
        label: "Black"
        minimum: 0
        maximum: 1
        configValue: Config.theme.cmykGainK
        onChanged: value => { Config.theme.cmykGainK = value; }
    }

    StyledText {
        text: "Per-ink flood"
        font.bold: true
        Layout.topMargin: Styling.spacing(4)
    }
    ParamSlider {
        label: "Cyan"
        minimum: 0
        maximum: 0.5
        configValue: Config.theme.cmykFloodC
        onChanged: value => { Config.theme.cmykFloodC = value; }
    }
    ParamSlider {
        label: "Magenta"
        minimum: 0
        maximum: 0.5
        configValue: Config.theme.cmykFloodM
        onChanged: value => { Config.theme.cmykFloodM = value; }
    }
    ParamSlider {
        label: "Yellow"
        minimum: 0
        maximum: 0.5
        configValue: Config.theme.cmykFloodY
        onChanged: value => { Config.theme.cmykFloodY = value; }
    }
    ParamSlider {
        label: "Black"
        minimum: 0
        maximum: 0.5
        configValue: Config.theme.cmykFloodK
        onChanged: value => { Config.theme.cmykFloodK = value; }
    }
}
