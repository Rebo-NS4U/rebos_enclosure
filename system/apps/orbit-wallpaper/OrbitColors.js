.pragma library

function luminance(c) {
    function linear(v) { return v <= 0.04045 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }
    return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
}

// Lift or shade low-contrast wirework just enough to resolve against the paper.
function wellColor(paper, accent) {
    const bg = luminance(paper);
    const edge = bg < 0.179 ? 1 : 0;
    for (let step = 0; step <= 32; step++) {
        const t = step / 32;
        const c = Qt.rgba(accent.r + (edge - accent.r) * t,
                          accent.g + (edge - accent.g) * t,
                          accent.b + (edge - accent.b) * t, 1);
        const fg = luminance(c);
        if ((Math.max(bg, fg) + 0.05) / (Math.min(bg, fg) + 0.05) >= 3)
            return c;
    }
    return accent;
}
