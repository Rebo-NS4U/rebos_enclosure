"""Verify the assistant-only Orbit Dither style matches the Orbit wallpaper's 1-bit look."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2] / "system/apps/assistant"


class OrbitDitherThemeTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("node"), "Node is required")
    def test_surfaces(self):
        source = (ROOT / "modules/theme/ShellStyles.js").read_text().replace(".pragma library", "")
        script = source + """
const assert = require('node:assert/strict');
const p = {background:'#000000', foreground:'#e5e1e3', primary:'#6957d4', onPrimary:'#ffffff',
  secondary:'#f2f2f2', onSecondary:'#000000', tertiary:'#8157e6', onTertiary:'#ffffff',
  error:'#ffb4ab', onError:'#690005'};
// Sidebar-only: the shared style picker (and the bar's style list) never offers it.
assert.ok(!styles.some(entry => entry.id === 'orbit-dither'));
assert.ok(sidebarStyles.some(entry => entry.id === 'orbit-dither'));
const frame = surface('orbit-dither', 'bg', p, 20);
assert.equal(frame.gradient[0][0], '#000000');
assert.deepEqual(frame.border, ['#6957d4', 2]);
assert.equal(frame.opacity, 1);
for (const role of ['pane', 'common', 'internalbg']) {
  const panel = surface('orbit-dither', role, p, 20);
  assert.equal(panel.gradient[0][0], '#000000');
  assert.equal(panel.gradientType, 'linear');
  assert.equal(panel.border[1], 1);
  assert.ok(contrast(panel.itemColor, '#000000') >= 7);
}
// Hover and selection use the ordered dither of the wallpaper's fading accents.
const focus = surface('orbit-dither', 'focus', p, 20);
assert.equal(focus.gradientType, 'halftone');
assert.notEqual(focus.halftoneDotColor, focus.halftoneBackgroundColor);
assert.ok(contrast(focus.itemColor, focus.halftoneDotColor) >= 4.5);
assert.ok(contrast(focus.itemColor, focus.halftoneBackgroundColor) >= 4.5);
const button = surface('orbit-dither', 'primary', p, 20);
assert.equal(button.gradient[0][0], '#6957d4');
assert.ok(contrast(button.itemColor, '#6957d4') >= 4.5);
assert.equal(surface('orbit-dither', 'transparent', p, 20).opacity, 0);
"""
        result = subprocess.run(["node", "-e", script], capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def test_sidebar_setting(self):
        styling = (ROOT / "modules/theme/Styling.qml").read_text()
        config = (ROOT / "config/Config.qml").read_text()
        defaults = (ROOT / "config/defaults/ai.js").read_text()
        self.assertIn("Config.ai?.sidebarStyle", styling)
        self.assertIn('property string sidebarStyle: ""', config)
        self.assertIn('ai.sidebarStyle === "orbit-dither" ? 0 : theme.roundness', config)
        self.assertIn('"sidebarStyle": ""', defaults)


if __name__ == "__main__":
    unittest.main()
