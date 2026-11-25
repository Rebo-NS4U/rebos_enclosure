pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.config
import qs.modules.components
import qs.modules.services
import qs.modules.theme

SettingsGroup {
    id: root
    title: "Liquid glass"
    description: "Lniri's refractive liquid-glass rendering for shell surfaces and Kitty. Changes save and apply automatically; they take effect in the Lniri (Liquid Glass) session."

    SettingsToggleRow {
        Layout.fillWidth: true
        label: "Liquid glass"
        description: Config.performance.liquidGlass && DesktopLiquidGlass.compositorMissing
            ? "Lniri isn't installed. Rules are saved and apply when you log into the Lniri session."
            : "Refract the wallpaper through shell surfaces and Kitty"
        checked: Config.performance.liquidGlass
        onToggled: checked => {
            Config.performance.liquidGlass = checked;
        }
    }

    StyledText { text: "Shader mode"; font.bold: true; visible: Config.performance.liquidGlass }
    SettingsComboBox {
        objectName: "liquid-glass-mode"
        Layout.fillWidth: true
        visible: Config.performance.liquidGlass
        model: [{label: "Liquid (water-drop optics)", value: "liquid"},
                {label: "KWin glass (Snell's law + caustics)", value: "kwin-glass"}]
        textRole: "label"
        valueRole: "value"
        currentIndex: Config.performance.liquidGlassMode === "kwin-glass" ? 1 : 0
        onActivated: {
            Config.performance.liquidGlassMode = currentValue;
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

    ParamSlider {
        visible: Config.performance.liquidGlass
        label: "Liquidity"
        minimum: 0
        maximum: 2
        configValue: Config.performance.liquidGlassLiquidity
        onChanged: value => { Config.performance.liquidGlassLiquidity = value; }
    }
    ParamSlider {
        visible: Config.performance.liquidGlass
        label: "Refraction strength"
        minimum: 1
        maximum: 6
        configValue: Config.performance.liquidGlassRefraction
        onChanged: value => { Config.performance.liquidGlassRefraction = value; }
    }
    ParamSlider {
        visible: Config.performance.liquidGlass
        label: "Edge lighting"
        minimum: 0
        maximum: 1
        configValue: Config.performance.liquidGlassEdgeLighting
        onChanged: value => { Config.performance.liquidGlassEdgeLighting = value; }
    }
    ParamSlider {
        visible: Config.performance.liquidGlass
        label: "Fringing"
        minimum: 0
        maximum: 1
        configValue: Config.performance.liquidGlassFringing
        onChanged: value => { Config.performance.liquidGlassFringing = value; }
    }

    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        visible: Config.performance.liquidGlass
        text: "Higher liquidity and refraction deepen the optical distortion; edge lighting blends the wallpaper colors into window rims. Kitty uses background refraction while the shell keeps its surfaces crisp."
        color: Colors.overSurfaceVariant
        font.pixelSize: Styling.fontSize(-1)
    }

    StyledText {
        Layout.fillWidth: true
        wrapMode: Text.WordWrap
        text: DesktopLiquidGlass.error || (DesktopLiquidGlass.busy ? "Applying liquid glass settings…"
            : Config.performance.liquidGlass && DesktopLiquidGlass.compositorMissing
                ? "Lniri isn't installed. Install it with its one-line installer, then pick the Lniri (Liquid Glass) session at login."
                : "Your selection is saved automatically.")
        color: DesktopLiquidGlass.error ? Colors.error : Colors.overSurfaceVariant
        font.pixelSize: Styling.fontSize(-1)
    }
}
