"""Verify the CMYK halftone shell style and its settings."""
import shutil
import subprocess
import unittest
from pathlib import Path

from test_visual_polish import run_qml, ROOT


class CmykHalftoneThemeTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which('node'), 'Node required')
    def test_style_registered_and_opaque(self):
        source = (ROOT / 'system/apps/shell/modules/theme/ShellStyles.js').read_text().replace('.pragma library', '')
        script = source + '''
const assert = require('node:assert/strict');
const entry = styles.find(s => s.id === "cmyk-halftone");
assert.ok(entry, "cmyk-halftone must be registered");
assert.equal(entry.label, "Halftone Press");
const p = {
    background: "#101820", foreground: "#f4f4f4", primary: "#a0d8b0",
    secondary: "#d8b0a0", tertiary: "#c8b0e0", error: "#ffb4ab",
    onPrimary: "#101820", onSecondary: "#101820", onTertiary: "#101820", onError: "#101820"
};
const o = surface("cmyk-halftone", "bg", p).opacity;
assert.ok(o > 0.5 && o < 1, "Halftone Press panels must be translucent");
console.log("NODE_CMYK_HALFTONE_OK");
'''
        result = subprocess.run(['node', '-e', script], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('NODE_CMYK_HALFTONE_OK', result.stdout + result.stderr)

    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_surface_and_settings_render(self):
        status, output = run_qml(ROOT / 'system/apps/shell', '''import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.modules.theme
import qs.modules.components
import qs.modules.widgets.dashboard.controls
ShellRoot {
 FloatingWindow { visible:true; implicitWidth:640; implicitHeight:480
  StyledRect { id: popup; width:300; height:160; variant:"popup"; styleOverride:"cmyk-halftone" }
  StyledRect { id: button; y:180; width:140; height:36; variant:"common"; buttonSurface:true; styleOverride:"cmyk-halftone" }
  StyledRect { id: pane; y:300; width:200; height:60; variant:"pane"; styleOverride:"cmyk-halftone" }
  HalftoneSettings { id: settings; y:230; width:460 }
 }
 TestCase { id: test; when: false }
 Timer { interval: 800; running: true; onTriggered: { try {
  const surface = test.findChild(popup, "cmyk-halftone-surface");
  if (!surface) throw Error("Popup must contain CMYK halftone surface");
  if (test.findChild(button, "cmyk-halftone-surface"))
   throw Error("Button surface must not use halftone effect");
  HalftonePrint.wallpaper = HalftonePrint.parse("[General]\\nhalftoneDotSize=5\\nhalftoneStock=dark\\nhalftoneInks=press\\naccent=@Variant(x)\\n");
  if (HalftonePrint.following !== true)
   throw Error("HalftonePrint.following must be true with wallpaper settings loaded");
  if (surface.cellSize !== 5)
   throw Error("surface.cellSize " + surface.cellSize + " must follow wallpaper dotSize 5");
  if (surface.stock !== 0)
   throw Error("surface.stock " + surface.stock + " must be 0 for dark stock");
  if (surface.pressInks !== true)
   throw Error("surface.pressInks must be true for press inks");
  if (HalftonePrint.wallpaper.accent !== undefined)
   throw Error("QSettings @Variant values must be ignored");
  Config.theme.cmykFollowWallpaper = false;
  Config.theme.cmykDotSize = 7;
  Config.theme.cmykStock = "vivid";
  Config.theme.cmykSampling = "pixel";
  if (surface.cellSize !== 7)
   throw Error("surface.cellSize " + surface.cellSize + " must be theme dotSize 7 after opting out");
  if (surface.stock !== 2)
   throw Error("surface.stock " + surface.stock + " must be 2 for vivid stock");
  if (surface.sampling !== 1)
   throw Error("surface.sampling must be 1 after setting pixel sampling");
  if (!test.findChild(settings, "cmyk-follow-wallpaper"))
   throw Error("Settings must contain the follow-wallpaper toggle");
  if (!test.findChild(settings, "cmyk-stock-vivid"))
   throw Error("Settings must contain the vivid paper button");
  if (test.findChild(pane, "cmyk-halftone-surface"))
   throw Error("Nested panes must stay flat");
  console.log("CMYK_HALFTONE_THEME_PASSED");
  Qt.quit();
 } catch (e) { console.error(e); Qt.exit(1); } } }
}''')
        self.assertEqual(status, 0, output[-6000:])
        self.assertIn('CMYK_HALFTONE_THEME_PASSED', output)
        for error in ('ReferenceError', 'TypeError', 'QML StyledRect: SyntaxError', 'Error loading QML', 'Unable to assign'):
            self.assertNotIn(error, output)
