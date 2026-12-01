.pragma library

function clone(obj) {
    return JSON.parse(JSON.stringify(obj));
}

function validate(current, defaults, keyName) {
    if (current === undefined || current === null) {
        return clone(defaults);
    }

    if (Array.isArray(defaults)) {
        if (!Array.isArray(current)) {
            return clone(defaults);
        }
        return current;
    }

    if (typeof defaults === 'object') {
        if (typeof current !== 'object' || Array.isArray(current)) {
            return clone(defaults);
        }

        const result = {};
        for (const key in defaults) {
            result[key] = validate(current[key], defaults[key], key);
        }
        return result;
    }

    if (typeof current !== typeof defaults) {
        return defaults;
    }

    if (keyName === "shellStyle" && (current === "glyph" || current === "nebula")) return defaults;
    if (keyName === "shellStyle" && ["frosted-ceramic", "suspended-film", "circuit-glass", "prism-glass", "optical-instrument"].includes(current)) return "guilloche";
    if (keyName === "shellStyle" && current === "smoked-acrylic") return "glass-vault";
    if (keyName === "shellStyle" && current === "glass-console") return "radar-station";
    if (keyName === "shellStyle" && current === "liquid-glass") return "radar-station";
    if (keyName === "shellStyle" && current === "condensation") return "radar-station";
    if (keyName === "shellStyle" && current === "dithered") return "quiet";
    if (keyName === "shellStyle" && ["glass", "quiet", "colorful", "custom", "instrument", "frosted", "monolith", "blueprint", "terminal-hardware", "glass-vault", "radar-station", "guilloche", "canopy", "orbital", "metropolis", "clear-glass", "cmyk-halftone"].indexOf(current) === -1) {
        return defaults;
    }
    if (keyName === "desktopBlur" && ["medium", "light", "shell", "off"].indexOf(current) === -1) return defaults;
    if (keyName === "liquidGlassMode" && ["liquid", "kwin-glass"].indexOf(current) === -1) return defaults;
    if (keyName === "liquidGlassLiquidity") {
        return Number.isFinite(current) ? Math.round(Math.max(0, Math.min(2, current)) * 100) / 100 : defaults;
    }
    if (keyName === "liquidGlassRefraction") {
        return Number.isFinite(current) ? Math.round(Math.max(1, Math.min(6, current)) * 100) / 100 : defaults;
    }
    if (keyName === "liquidGlassEdgeLighting" || keyName === "liquidGlassFringing") {
        return Number.isFinite(current) ? Math.round(Math.max(0, Math.min(1, current)) * 100) / 100 : defaults;
    }
    if (keyName === "cmykSampling" && ["center", "pixel"].indexOf(current) === -1) return defaults;
    if (keyName === "cmykInks" && ["press", "digital"].indexOf(current) === -1) return defaults;
    if (keyName === "cmykStock" && ["dark", "light", "vivid"].indexOf(current) === -1) return defaults;
    if (keyName === "cmykOverlap" || keyName === "cmykFollowWallpaper") return typeof current === "boolean" ? current : defaults;
    if (keyName === "cmykDotSize") {
        return Number.isFinite(current) ? Math.round(Math.max(4, Math.min(32, current)) * 2) / 2 : defaults;
    }
    if (["cmykGooeyness", "cmykGridNoise", "cmykSoftness", "cmykStrength", "cmykGrain", "cmykGrainOverlay", "cmykGainC", "cmykGainM", "cmykGainY", "cmykGainK"].includes(keyName)) {
        return Number.isFinite(current) ? Math.round(Math.max(0, Math.min(1, current)) * 100) / 100 : defaults;
    }
    if (keyName === "cmykContrast") {
        return Number.isFinite(current) ? Math.round(Math.max(0.5, Math.min(2, current)) * 100) / 100 : defaults;
    }
    if (["cmykFloodC", "cmykFloodM", "cmykFloodY", "cmykFloodK"].includes(keyName)) {
        return Number.isFinite(current) ? Math.round(Math.max(0, Math.min(0.5, current)) * 100) / 100 : defaults;
    }
    if (keyName === "ditherPalette" && ["original", "teal-orange", "tint"].indexOf(current) === -1) return defaults;
    if (keyName === "ditherTintColor") return /^#[0-9a-f]{6}$/i.test(current) ? current.toLowerCase() : defaults;
    if (keyName === "ditherBorder" && ["band", "dotted", "double"].indexOf(current) === -1) return defaults;
    if (keyName === "wallpaperDitherStrength" && ["normal", "strong", "intense"].indexOf(current) === -1) return defaults;
    if (keyName === "buttonFinish" && current === "inset") return "grip";
    if (keyName === "buttonFinish" && current === "underline") return "rivets";
    if (keyName === "buttonFinish" && !["default", "grip", "rivets"].includes(current)) return defaults;
    if (keyName === "backgroundFinish" && current === "wash") return "dots";
    if (keyName === "backgroundFinish" && current === "two-tone") return "ruled";
    if (keyName === "backgroundFinish" && !["default", "dots", "ruled"].includes(current)) return defaults;
    if (keyName === "shellTransparency") return Number.isFinite(current) ? Math.round(Math.max(-1, Math.min(100, current))) : defaults;
    if (keyName === "blurStrength" || keyName === "ditherStrength") {
        return Number.isFinite(current) ? Math.round(Math.max(0, Math.min(100, current))) : defaults;
    }

    if (keyName === "islandAppearance" && ["glass", "classic"].indexOf(current) === -1) {
        return defaults;
    }
    if (keyName === "controlsStyle" && ["arcs", "rings", "bars"].indexOf(current) === -1) {
        return defaults;
    }
    if (keyName === "controlsStatusColors") return typeof current === "boolean" ? current : defaults;
    if (keyName === "islandOpacity" || keyName === "islandAccent") {
        if (!Number.isFinite(current)) return defaults;
        return Math.round(Math.max(keyName === "islandOpacity" ? 20 : 0, Math.min(100, current)));
    }

    if (keyName === "gradientType") {
        const validTypes = ["linear", "radial", "halftone"];
        if (validTypes.indexOf(current) === -1) {
            return defaults;
        }
    }

    if (keyName === "position") {
        const validPositions = ["top", "bottom"];
        if (validPositions.indexOf(current) === -1) {
            return defaults;
        }
    }

    if (keyName === "style") {
        const validStyles = ["default", "island"];
        if (validStyles.indexOf(current) === -1) {
            return defaults;
        }
    }

    if (keyName === "sidebarPosition") {
        const validSidebarPositions = ["left", "right"];
        if (validSidebarPositions.indexOf(current) === -1) {
            return defaults;
        }
    }

    if (keyName === "unit") {
        const validUnits = ["C", "F"];
        if (validUnits.indexOf(current) === -1) {
            return defaults;
        }
    }

    return current;
}
