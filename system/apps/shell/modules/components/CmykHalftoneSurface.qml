import QtQuick
import qs.config
import qs.modules.theme

ShaderEffect {
    id: root
    objectName: "cmyk-halftone-surface"

    required property color baseColor

    anchors.fill: parent

    readonly property bool pressInks: Config.theme.cmykInks === "press"

    property vector2d size: Qt.vector2d(width, height)
    property real cellSize: Config.theme.cmykDotSize
    property real sampling: Config.theme.cmykSampling === "pixel" ? 1 : 0
    property real overlap: Config.theme.cmykOverlap ? 1 : 0
    property real gooeyness: Config.theme.cmykGooeyness
    property real gridNoise: Config.theme.cmykGridNoise
    property real softness: Config.theme.cmykSoftness
    property real contrast: Config.theme.cmykContrast
    property real strength: Config.theme.cmykStrength

    property vector4d gains: Qt.vector4d(
        Config.theme.cmykGainC,
        Config.theme.cmykGainM,
        Config.theme.cmykGainY,
        Config.theme.cmykGainK
    )
    property vector4d floods: Qt.vector4d(
        Config.theme.cmykFloodC,
        Config.theme.cmykFloodM,
        Config.theme.cmykFloodY,
        Config.theme.cmykFloodK
    )

    property color inkC: pressInks ? "#00b3ff" : "#00ffff"
    property color inkM: pressInks ? "#fc4f9d" : "#ff00ff"
    property color inkY: pressInks ? "#ffd900" : "#ffff00"
    property color inkK: pressInks ? "#231f20" : "#000000"
    property color paper: pressInks ? "#fbfaf4" : "#ffffff"

    property color fill: baseColor
    property color accentA: Colors.primary
    property color accentB: Colors.secondary
    property color accentC: Colors.tertiary

    property real radius: 0

    vertexShader: "cmyk_halftone.vert.qsb"
    fragmentShader: "cmyk_halftone.frag.qsb"
}
