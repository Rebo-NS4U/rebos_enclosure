pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

// Effective print settings for the Halftone Press style. While the theme
// follows the wallpaper, values mirror the Orbit wallpaper's halftone.
Singleton {
    id: root

    // Parsed appearance.ini values (strings); colour variants are skipped.
    property var wallpaper: ({})
    readonly property bool wallpaperLoaded: Object.keys(wallpaper).length > 0
    readonly property bool following: Config.theme.cmykFollowWallpaper && wallpaperLoaded

    readonly property real dotSize: following ? Math.max(4, Math.min(32, num("halftoneDotSize", 12))) : Config.theme.cmykDotSize
    readonly property string sampling: following ? str("halftoneSampling", ["center", "pixel"], "center") : Config.theme.cmykSampling
    readonly property bool overlap: following ? bool("halftoneOverlap", true) : Config.theme.cmykOverlap
    readonly property real gooeyness: following ? num("halftoneGooeyness", 0) : Config.theme.cmykGooeyness
    readonly property real softness: following ? num("halftoneSoftness", 0.5) : Config.theme.cmykSoftness
    readonly property real gridNoise: following ? num("halftoneGridNoise", 0) : Config.theme.cmykGridNoise
    readonly property real contrast: following ? num("halftoneContrast", 1) : Config.theme.cmykContrast
    readonly property real grain: following ? num("halftoneGrain", 0) : Config.theme.cmykGrain
    readonly property real grainOverlay: following ? num("halftoneGrainOverlay", 0) : Config.theme.cmykGrainOverlay
    readonly property string inks: following ? str("halftoneInks", ["press", "digital"], "digital") : Config.theme.cmykInks
    readonly property string stock: following ? str("halftoneStock", ["dark", "light", "vivid"], "vivid") : Config.theme.cmykStock

    function parse(text) {
        const result = {};
        for (const raw of String(text || "").split("\n")) {
            const line = raw.trim();
            if (!line || line.startsWith("[") || line.startsWith(";") || line.startsWith("#"))
                continue;
            const at = line.indexOf("=");
            if (at < 1)
                continue;
            const value = line.slice(at + 1).trim();
            if (value.startsWith("@"))
                continue;
            result[line.slice(0, at).trim()] = value;
        }
        return result;
    }

    function num(key, fallback) {
        const value = parseFloat(wallpaper[key]);
        return Number.isFinite(value) ? value : fallback;
    }

    function str(key, allowed, fallback) {
        return allowed.indexOf(wallpaper[key]) !== -1 ? wallpaper[key] : fallback;
    }

    function bool(key, fallback) {
        return wallpaper[key] === "true" ? true : wallpaper[key] === "false" ? false : fallback;
    }

    function reloadWallpaper() {
        file.reload();
    }

    FileView {
        id: file
        path: Quickshell.env("HOME") + "/.config/enclosure/orbit-wallpaper/appearance.ini"
        preload: true
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.wallpaper = root.parse(text())
        onLoadFailed: root.wallpaper = ({})
    }
}
