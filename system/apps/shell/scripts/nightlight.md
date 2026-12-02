# Night Light

`NightLightService.qml` adjusts the display through
[gammastep](https://gitlab.com/chinstrap/gammastep). gammastep ships in the
`extra` repository and speaks the same `wlr-gamma-control` Wayland protocol the
desktop exposes, so no D-Bus activation or user service is needed.

```sh
gammastep -m wayland -O 4500   # apply 4500K
gammastep -m wayland -O 6500   # neutral (disable)
```

Gamma control is exclusive per output, and the ramp persists only while the
client stays connected, so the shell keeps a single resident gammastep process
and restarts it whenever the temperature changes (the latest value wins during
a restart). Off applies 6500K while retaining the selected warm temperature.
`active` reflects the last requested warm temperature; `desiredActive` handles
pending toggles and strength changes. Failed starts retain an error and revert
the toggle.

Diagnostics:

```sh
gammastep -m wayland -O 4500
gammastep -m wayland -O 6500
```

The previous backend (`wl-gammarelay-rs` via D-Bus) was retired because its
name registration stopped routing on dbus-broker; gammastep avoids that layer
entirely.
