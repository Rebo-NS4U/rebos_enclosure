import QtQuick
import qs.config
import qs.modules.theme

// Halftone Press surface. Print settings come from HalftonePrint, which
// mirrors the Orbit wallpaper's halftone unless the theme opts out.
ShaderEffect {
    id: root
    objectName: "cmyk-halftone-surface"

    required property color baseColor

    anchors.fill: parent

    readonly property bool pressInks: HalftonePrint.inks === "press"

    property vector2d size: Qt.vector2d(width, height)
    property real cellSize: HalftonePrint.dotSize
    property real sampling: HalftonePrint.sampling === "pixel" ? 1 : 0
    property real overlap: HalftonePrint.overlap ? 1 : 0
    property real gooeyness: HalftonePrint.gooeyness
    property real gridNoise: HalftonePrint.gridNoise
    property real softness: HalftonePrint.softness
    property real contrast: HalftonePrint.contrast
    property real strength: Config.theme.cmykStrength
    property real grainMixer: HalftonePrint.grain
    property real grainOverlay: HalftonePrint.grainOverlay
    property real stock: HalftonePrint.stock === "vivid" ? 2 : HalftonePrint.stock === "light" ? 1 : 0

    property vector4d gains: Qt.vector4d(Config.theme.cmykGainC, Config.theme.cmykGainM,
                                         Config.theme.cmykGainY, Config.theme.cmykGainK)
    property vector4d floods: Qt.vector4d(Config.theme.cmykFloodC, Config.theme.cmykFloodM,
                                          Config.theme.cmykFloodY, Config.theme.cmykFloodK)

    property color inkC: pressInks ? "#00b3ff" : "#00ffff"
    property color inkM: pressInks ? "#fc4f9d" : "#ff00ff"
    property color inkY: pressInks ? "#ffd900" : "#ffff00"
    property color inkK: pressInks ? "#231f20" : "#000000"
    property color paper: pressInks ? "#fbfaf4" : "#ffffff"

    property color fill: baseColor
    property color ink: Colors.overBackground
    property color accentA: Colors.primary
    property color accentB: Colors.tertiary

    property real radius: 0

    vertexShader: "cmyk_halftone.vert.qsb"
    fragmentShader: "cmyk_halftone.frag.qsb"
}
