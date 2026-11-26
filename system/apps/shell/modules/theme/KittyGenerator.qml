import QtQuick
import Quickshell
import Quickshell.Io
import qs.config

QtObject {
    id: root

    // Native terminal geometry follows the selected shell treatment.
    // Keep the dedicated monospace font so terminal cell alignment is preserved.
    function appearance(style) {
        const profiles = {
            "cmyk-halftone": {padding: "12 16", border: "2pt", margin: 0, cursor: "block", tabs: "slant", separator: " ", blink: 0.5, trail: 0},
            "canopy": {padding: "16 18", border: "0.5pt", margin: 0, cursor: "beam", tabs: "fade", separator: "  ", blink: 0.55, trail: 0},
            "orbital": {padding: "14 18", border: "1pt", margin: 1, cursor: "underline", tabs: "separator", separator: "  ·  ", blink: 0, trail: 0},
            "metropolis": {padding: "12 16", border: "1.5pt", margin: 1, cursor: "block", tabs: "slant", separator: "  │  ", blink: 0, trail: 0},
            "clear-glass": {padding: "14 16", border: "0.5pt", margin: 0, cursor: "beam", tabs: "fade", separator: "  ", blink: 0.55, trail: 0},
            "glass-vault": {padding: "18 20", border: "2pt", margin: 2, cursor: "block", tabs: "separator", separator: "  ┃  ", blink: 0, trail: 0},
            "radar-station": {padding: "14 18", border: "1pt", margin: 1, cursor: "underline", tabs: "separator", separator: "  ┆  ", blink: 0, trail: 0},
            "guilloche": {padding: "14 18", border: "1pt", margin: 0, cursor: "block", tabs: "fade", separator: "  ", blink: 0.55, trail: 0},
            "monolith": {padding: "16 20", border: "0pt", margin: 0, cursor: "block", tabs: "separator", separator: "  ┃  ", blink: 0, trail: 0},
            "blueprint": {padding: "12 16", border: "1pt", margin: 2, cursor: "underline", tabs: "separator", separator: "  │  ", blink: 0, trail: 0},
            "terminal-hardware": {padding: "14 18", border: "2pt", margin: 3, cursor: "block", tabs: "powerline", separator: " │ ", blink: 0, trail: 0},
            "frosted": {padding: "12 14", border: "0.5pt", margin: 0, cursor: "beam", tabs: "fade", separator: "  ", blink: 0.55, trail: 100},
            "colorful": {padding: "10 14", border: "1pt", margin: 0, cursor: "beam", tabs: "slant", separator: "  ", blink: 0.55, trail: 60}
        };
        const p = profiles[style] || profiles.frosted;
        return `# Shell rendering style: ${style}\n`
            + `window_padding_width ${p.padding}\nwindow_margin_width ${p.margin}\n`
            + `single_window_padding_width -1\nsingle_window_margin_width -1\n`
            + `window_border_width ${p.border}\ndraw_minimal_borders no\n`
            + `cursor_shape ${p.cursor}\ncursor_shape_unfocused hollow\n`
            + `cursor_blink_interval ${p.blink}\ncursor_trail ${p.trail}\n`
            + `tab_bar_style ${p.tabs}\ntab_separator "${p.separator}"\n`
            + `tab_powerline_style slanted\nactive_tab_font_style bold\ninactive_tab_font_style normal\n`
            + `dynamic_background_opacity yes\n`;
    }

    function render(Colors) {
        if (!Colors)
            return "";
        // Kitty colors are RGB; QColor serializes translucent colors as #AARRGGBB.
        // Composite alpha against the terminal background rather than exporting it.
        const base = Qt.color(Colors.background);
        const fmt = value => {
            const color = Qt.color(value);
            const channel = (component, background) => Math.round(
                (component * color.a + background * (1 - color.a)) * 255
            ).toString(16).padStart(2, "0");
            return "#" + channel(color.r, base.r) + channel(color.g, base.g) + channel(color.b, base.b);
        };

        const cursor = fmt(Colors.primary);
        const cursorText = fmt(Colors.overPrimary);

        const foreground = fmt(Colors.overSurface);
        const background = fmt(Colors.background);
        const selectionForeground = fmt(Colors.overPrimary);
        const selectionBackground = fmt(Colors.primary);
        const urlColor = fmt(Colors.primary);
        const backgroundOpacity = Colors.opacity;

        // black
        const color0 = fmt(Colors.surfaceContainerLow);
        const color8 = fmt(Colors.outline);

        // red
        const color1 = fmt(Colors.red);
        const color9 = fmt(Colors.lightRed);

        // green
        const color2 = fmt(Colors.green);
        const color10 = fmt(Colors.lightGreen);

        // yellow
        const color3 = fmt(Colors.yellow);
        const color11 = fmt(Colors.lightYellow);

        // blue
        // User requested primary for color4
        const color4 = fmt(Colors.primary);
        const color12 = fmt(Colors.lightBlue);

        // magenta
        const color5 = fmt(Colors.magenta);
        const color13 = fmt(Colors.lightMagenta);

        // cyan
        const color6 = fmt(Colors.cyan);
        const color14 = fmt(Colors.lightCyan);

        // white
        const color7 = fmt(Colors.overSurfaceVariant);
        const color15 = fmt(Colors.overSurface);

        // Kitty uses points; QML theme typography uses pixels.
        let conf = `font_family ${Config.theme.monoFont}\nfont_size ${Config.theme.monoFontSize * 0.75}\n`;
        const style = Colors.style || Config.theme.shellStyle;
        conf += appearance(style);
        if (style === "glyph") {
            const art = "~/.config/quickshell/modules/components/glyph-orbits.png";
            conf += `background_image ${art}\nbackground_image_layout cscaled\nbackground_tint 0\n`;
        }
        conf += `cursor ${cursor}\n`;
        conf += `cursor_text_color ${cursorText}\n\n`;

        conf += `foreground ${foreground}\n`;
        conf += `background ${background}\n`;
        conf += `background_opacity ${backgroundOpacity}\n`;
        conf += `selection_foreground ${selectionForeground}\n`;
        conf += `selection_background ${selectionBackground}\n`;
        conf += `url_color ${urlColor}\n\n`;

        conf += `active_border_color ${fmt(Colors.primary)}\n`;
        conf += `inactive_border_color ${fmt(Colors.outlineVariant)}\n`;
        conf += `bell_border_color ${fmt(Colors.error)}\n`;
        conf += `tab_bar_background ${background}\n`;
        conf += `tab_bar_margin_color ${background}\n`;
        conf += `active_tab_background ${fmt(Colors.primary)}\n`;
        conf += `active_tab_foreground ${fmt(Colors.overPrimary)}\n`;
        conf += `inactive_tab_background ${fmt(Colors.surface)}\n`;
        conf += `inactive_tab_foreground ${fmt(Colors.overSurfaceVariant)}\n`;
        conf += `mark1_background ${fmt(Colors.primary)}\n`;
        conf += `mark1_foreground ${fmt(Colors.overPrimary)}\n`;
        conf += `mark2_background ${fmt(Colors.secondary)}\n`;
        conf += `mark2_foreground ${fmt(Colors.overSecondary)}\n`;
        conf += `mark3_background ${fmt(Colors.tertiary)}\n`;
        conf += `mark3_foreground ${fmt(Colors.overTertiary)}\n\n`;

        conf += `# black\n`;
        conf += `color0 ${color0}\n`;
        conf += `color8 ${color8}\n\n`;

        conf += `# red\n`;
        conf += `color1 ${color1}\n`;
        conf += `color9 ${color9}\n\n`;

        conf += `# green\n`;
        conf += `color2 ${color2}\n`;
        conf += `color10 ${color10}\n\n`;

        conf += `# yellow\n`;
        conf += `color3 ${color3}\n`;
        conf += `color11 ${color11}\n\n`;

        conf += `# blue\n`;
        conf += `color4 ${color4}\n`;
        conf += `color12 ${color12}\n\n`;

        conf += `# magenta\n`;
        conf += `color5 ${color5}\n`;
        conf += `color13 ${color13}\n\n`;

        conf += `# cyan\n`;
        conf += `color6 ${color6}\n`;
        conf += `color14 ${color14}\n\n`;

        conf += `# white\n`;
        conf += `color7 ${color7}\n`;
        conf += `color15 ${color15}\n`;

        return conf;
    }

    function generate(Colors) {
        const conf = render(Colors);
        if (!conf) return;
        const kittyConfPath = Quickshell.env("HOME") + "/.cache/rebos_shell/kitty.conf";

        // Ensure directory exists and write file
        const cmd = `
            mkdir -p "$(dirname "${kittyConfPath}")" && \\
            echo "${conf}" > "${kittyConfPath}" && \\
            pkill -SIGUSR1 -x kitty || true
        `;

        writerProcess.submit(["sh", "-c", cmd]);
    }

    property ThemeWriter writerProcess: ThemeWriter {}
}
