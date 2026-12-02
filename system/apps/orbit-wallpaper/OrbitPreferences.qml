import QtCore
import QtQuick

Settings {
    location: Qt.resolvedUrl("appearance.ini")
    property color paper: "#000000"
    property color ink: "#f2f2f2"
    property color accent: "#d71921"
    property real orbitSpeed: 1
    property int starCount: 2200
    property bool showLabels: true
    property string wellAction: ""
    property string renderMode: "dither"
    property real halftoneDotSize: 12
    property string halftoneSampling: "center"
    property bool halftoneOverlap: true
    property real halftoneGooeyness: 0
    property real halftoneSmoothing: 1
    property string halftoneStock: "vivid"
    property real halftoneSoftness: 0.5
    property real halftoneGridNoise: 0
    property real halftoneContrast: 1
    property real halftoneGrain: 0
    property real halftoneGrainOverlay: 0
    property string halftoneInks: "digital"
}
