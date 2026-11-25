# Night Light

`NightLightService.qml` adjusts the display through
[gammastep](https://gitlab.com/chinstrap/gammastep), using its one-shot mode.
gammastep ships in the `extra` repository and speaks the same
`wlr-gamma-control` Wayland protocol the desktop already exposes, so no daemon,
D-Bus activation or user service is needed: each temperature change is a single
short-lived process.

```sh
gammastep -m wayland -O 4500   # apply 4500K and exit
gammastep -m wayland -O 6500   # neutral (disable)
```

The shell restores its saved enabled state and strength after startup/reload.
Off applies 6500K while retaining the selected warm temperature. Commands are
serialized, keeping the latest queued temperature. `active` reflects the last
successfully applied warm temperature; `desiredActive` handles pending toggles
and strength changes. Failed writes retain an error and revert the toggle.

Diagnostics:

```sh
gammastep -m wayland -O 4500
gammastep -m wayland -O 6500
```

The previous backend (`wl-gammarelay-rs` via D-Bus) was retired because its
name registration stopped routing on dbus-broker; gammastep avoids that layer
entirely.
