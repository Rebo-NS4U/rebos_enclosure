"""Load the Office shell window in real Quickshell and verify all three editors."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

APP = Path(__file__).resolve().parents[2] / 'system/apps/shell'
HARNESS = '''
import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.modules.theme
import qs.modules.widgets.office
ShellRoot {
 QtObject {
  id: helpers
  function findByName(item, name) {
   if (!item || typeof item !== "object") return null;
   if (item.objectName === name) return item;
   const kids = item.children;
   if (kids && kids.length) {
    for (let i = 0; i < kids.length; i++) {
     const found = findByName(kids[i], name);
     if (found) return found;
    }
   }
   if (item.contentItem) {
    const found = findByName(item.contentItem, name);
    if (found) return found;
   }
   if (item.data && item.data.length) {
    for (let i = 0; i < item.data.length; i++) {
     const found = findByName(item.data[i], name);
     if (found) return found;
    }
   }
   return null;
  }
 }
 OfficeWindow {
  id: office
  visible: true
  TestCase { id: tester; when: false }
  Timer { interval: 500; running: true; onTriggered: {
   try {
    Config.animDuration = 0;
    tester.verify(office !== null, "OfficeWindow loaded");
    const writer = helpers.findByName(office, "writer-editor");
    const sheets = helpers.findByName(office, "sheets-editor");
    const slides = helpers.findByName(office, "slides-placeholder");
    tester.verify(writer !== null, "Writer editor exists");
    tester.verify(sheets !== null, "Sheets editor exists");
    tester.verify(slides !== null, "Slides editor placeholder exists");
    tester.verify(writer.statusText !== undefined, "Writer exposes status text");
    tester.verify(sheets.statusText !== undefined, "Sheets exposes status text");
    office.currentApp = 1; tester.wait(30);
    tester.compare(office.currentApp, 1);
    office.currentApp = 2; tester.wait(30);
    tester.compare(office.currentApp, 2);
    office.currentApp = 0; tester.wait(30);
    console.log("OFFICE WINDOW PASSED"); Qt.quit();
   } catch(e) { console.error(e); Qt.exit(1); }
  } }
 }
}
'''


class OfficeWindowTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which('qs'), 'Quickshell required')
    def test_office_window_loads(self):
        with tempfile.TemporaryDirectory(prefix='enclosure-office-') as temporary:
            root = Path(temporary)
            for name in ('modules', 'config', 'assets'):
                shutil.copytree(APP / name, root / name)
            (root / 'runtime').mkdir(mode=0o700)
            (root / 'shell.qml').write_text(HARNESS)
            env = dict(os.environ, HOME=temporary, XDG_RUNTIME_DIR=str(root / 'runtime'),
                       QT_QPA_PLATFORM='offscreen', QT_QUICK_BACKEND='software', QT_QPA_PLATFORMTHEME='basic')
            for key in ('DISPLAY', 'WAYLAND_DISPLAY', 'DBUS_SESSION_BUS_ADDRESS'):
                env.pop(key, None)
            for key in ('XDG_CONFIG_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME'):
                env[key] = str(root / key)
            result = subprocess.run(['qs', '-p', temporary, '--no-color'], env=env,
                                    capture_output=True, text=True, timeout=35, cwd=root)
            output = result.stdout + result.stderr
            self.assertEqual(result.returncode, 0, output)
            self.assertIn('OFFICE WINDOW PASSED', output)
            self.assertNotIn('ReferenceError', output)
            self.assertNotIn('TypeError', output)


if __name__ == '__main__':
    unittest.main()
