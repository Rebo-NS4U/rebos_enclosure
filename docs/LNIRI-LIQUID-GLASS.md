# Lniri liquid glass

Enclosure optionally runs on [Lniri](https://github.com/TattvaOrg/Lniri), a
Niri 26.04 fork that adds a **liquid-glass** refraction engine to
`background-effect` in window and layer rules. The shipped
[`config/lniri/config.kdl`](../config/lniri/config.kdl) loads the standard
Niri profile and adds liquid-glass rendering, tunable live from
**Settings → Appearance → Liquid glass**.

Vanilla niri is unaffected: it never reads the Lniri profile, and the generated
override lives in `~/.cache/rebos_shell/niri-liquid-glass.kdl`, which only the
Lniri profile includes. The bundled Niri configuration contains no
liquid-glass blocks, so the two sessions can be selected side by side at the
login manager.

## Install Lniri

Lniri is not a pacman package and is not vendored. Install it with its own
one-line installer:

```bash
bash -c "$(curl -fsSL https://raw.githubusercontent.com/TattvaOrg/Lniri/main/install.sh)"
```

The installer adds a **Lniri (Liquid Glass)** session beside Niri and verifies
`libdisplay-info >= 0.3.0`. Then reboot and pick the Lniri session. The desktop
installer validates the shipped Lniri profile against the rendered Niri
configuration whenever `lniri` is on `PATH`; run `lniri validate` manually to
check either profile.

## How it works

1. `config/lniri/config.kdl` includes `~/.config/niri/config.kdl` (monitors,
   hardware, keybindings and window rules come along for free) and then the
   optional `~/.cache/rebos_shell/niri-liquid-glass.kdl` override.
2. The shell renders that override from `performance.json` with
   [`desktop_liquid_glass.py`](../system/apps/shell/scripts/desktop_liquid_glass.py),
   the same validated-cache pattern the blur settings use. Output is checked
   with `lniri validate` before it replaces the previous file, and the file is
   kept when Lniri is absent so the rules apply after a later install.
3. The Settings panel exposes the master toggle, the shader engine and four
   parameters. Turning the toggle off writes an inert comment-only file.

The generated rules refract the wallpaper through:

- the rebos shell namespace (`xray false`, crisp panels with liquid edges), and
- Kitty (`xray true`, background sampling through the glass).

## Parameters

| Setting | Range | Default | Meaning |
| --- | --- | --- | --- |
| Shader mode | `liquid` / `kwin-glass` | `liquid` | Fluid water-drop pipeline, or the KWin Snell's-law + caustic pipeline. |
| Liquidity | 0 – 2 | 0.8 | Water-drop optics intensity; 0 is standard glass. |
| Refraction strength | 1 – 6 | 4.0 | Overall refraction magnitude (IOR = 1.0 + strength). |
| Edge lighting | 0 – 1 | 0.5 | Wallpaper colors blended onto window rims. |
| Fringing | 0 – 1 | 0.4 | Chromatic dispersion along edges. |

Lniri supports more parameters (`power-factor`, `saturation`, `vibrancy`,
`adaptive-dim`, `physical-refraction`, `lens-distortion` and the kwin-glass
bevel options). Add them as a `liquid-glass { … }` block in
`~/.config/lniri/config.kdl` (the Settings values remain the defaults for the
generated rules). Rounded corners are required for curved refraction — the
enclosure profile already ships `geometry-corner-radius` and
`clip-to-geometry true`.

## Extending the glass to other apps

The generated override only matches the shell namespace and Kitty. To refract
another application, add a window rule to `~/.config/lniri/config.kdl` (or a
personal include), for example:

```kdl
window-rule {
    match app-id="org.gnome.Nautilus"
    background-effect {
        xray true
        liquid-glass {
            liquidity 0.8
            refraction-strength 4.0
            edge-lighting 0.5
        }
    }
}
```

Apply with `lniri validate` (a config error only affects the Lniri session).

## Removing Lniri

Run Lniri's `uninstall.sh` from its checkout (or delete `/usr/local/bin/lniri*`,
`/usr/local/lib/lniri`, the `lniri.desktop` session entry and the
`lniri-portals.conf` portal file). The enclosure profile is inert without the
binary, and selecting the standard Niri session keeps the desktop unchanged.
