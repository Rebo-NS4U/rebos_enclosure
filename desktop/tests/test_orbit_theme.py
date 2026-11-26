"""Exercise the wallpaper-owned style in the real Settings picker."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SHELL = Path(__file__).resolve().parents[2] / 'system/apps/shell'


class OrbitThemeTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_style_lock_and_restore(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for name in ('config', 'modules', 'assets'):
                (root / name).symlink_to(SHELL / name)
            (root / 'shell.qml').write_text('''
import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.modules.globals
import qs.modules.theme
import qs.modules.widgets.dashboard.controls

ShellRoot {
    FloatingWindow {
        visible: true
        ShellStyleSettings { id: picker; anchors.fill: parent }
        QtObject {
            id: wallpaper
            property bool orbitSelected: false
            property var orbitAppearance: ({paper: "#000000", ink: "#eeeeee", accent: "#f95600"})
        }
        TestCase { id: test; when: false }
        Timer {
            running: true
            interval: 200
            onTriggered: {
                GlobalStates.wallpaperManager = wallpaper;
                Config.theme.shellStyle = "canopy";
                const card = test.findChild(picker, "shell-style-canopy");
                wallpaper.orbitSelected = true;
                const locked = !card.enabled && picker.description.includes("Turn Orbit off")
                    && Styling.shellStyle === "orbit-wallpaper" && Config.theme.shellStyle === "canopy"
                    && !test.findChild(picker, "shell-style-orbit-wallpaper");
                wallpaper.orbitSelected = false;
                Qt.exit(locked && card.enabled && Styling.shellStyle === "canopy" ? 0 : 1);
            }
        }
    }
}
''')
            env = dict(os.environ, HOME=tmp, XDG_RUNTIME_DIR=tmp, QT_QPA_PLATFORM='offscreen',
                       QT_QUICK_BACKEND='software', QT_QPA_PLATFORMTHEME='basic')
            for name in ('CONFIG', 'CACHE', 'STATE', 'DATA'):
                env[f'XDG_{name}_HOME'] = str(root / ('test-' + name.lower()))
            for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'DBUS_SESSION_BUS_ADDRESS'):
                env.pop(key, None)
            result = subprocess.run(['qs', '-p', tmp], env=env, capture_output=True,
                                    text=True, timeout=15)
            self.assertEqual(result.returncode, 0, result.stderr + result.stdout)


if __name__ == '__main__':
    unittest.main()
