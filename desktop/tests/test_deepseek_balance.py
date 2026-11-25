"""Read the DeepSeek balance helper and render its bar badge offscreen."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import unittest
from http.server import BaseHTTPRequestHandler, HTTPServer

APP = Path(__file__).resolve().parents[2] / 'system/apps/shell'
SCRIPT = APP / 'scripts/deepseek_balance.py'

HARNESS = '''import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.modules.bar.layouts
import qs.modules.services
ShellRoot {
 FloatingWindow {
  visible: true; implicitWidth: 900; implicitHeight: 120
  Item { id: host; width: 900; height: 120 }
  TestCase { id: tester; when: false }
  Timer { interval: 900; running: true; onTriggered: {
   try {
    Config.animDuration = 0;
    Config.bar.pinned = true;
    const component = Qt.createComponent("modules/bar/layouts/IslandBar.qml");
    if (component.status !== Component.Ready) throw Error(component.errorString());
    const bar = component.createObject(host, {screen: Quickshell.screens[0]});
    if (!bar) throw Error("Could not create IslandBar");
    tester.wait(100);
    const badge = tester.findChild(bar, "deepseek-balance");
    const label = tester.findChild(bar, "deepseek-balance-text");
    if (!badge || !label) throw Error("The bar is missing the balance badge");
    if (badge.visible) throw Error("The badge must stay hidden without a balance");
    DeepSeekBalance.currency = "USD";
    DeepSeekBalance.total = "2.64";
    DeepSeekBalance.granted = "0.00";
    DeepSeekBalance.available = true;
    DeepSeekBalance.checkedAt = 1700000000;
    tester.tryVerify(() => badge.visible);
    if (DeepSeekBalance.summary !== "$2.64") throw Error("Wrong summary: " + DeepSeekBalance.summary);
    if (label.text !== "$2.64") throw Error("Wrong badge text: " + label.text);
    if (!DeepSeekBalance.tooltipDescription.includes("USD 2.64 total"))
     throw Error("Tooltip omits the balance: " + DeepSeekBalance.tooltipDescription);
    if (DeepSeekBalance.tooltipDescription.includes("0.00 granted"))
     throw Error("Tooltip must omit an unused grant");
    const box = bar.barHitbox;
    const pos = badge.mapToItem(bar, 0, 0);
    if (pos.x < box.x || pos.x + badge.width > box.x + box.width || badge.width <= 0)
     throw Error("The badge is outside the collapsed bar");
    const controls = tester.findChild(bar, "bar-controls");
    const controlsPos = controls.mapToItem(bar, 0, 0);
    if (pos.x >= controlsPos.x) throw Error("The badge must sit before the controls");
    DeepSeekBalance.currency = "CNY";
    DeepSeekBalance.granted = "1.00";
    if (DeepSeekBalance.summary !== "\\u00a52.64") throw Error("Wrong symbol: " + DeepSeekBalance.summary);
    if (!DeepSeekBalance.tooltipDescription.includes("CNY 1.00 granted"))
     throw Error("Tooltip omits the granted balance");
    DeepSeekBalance.failed = true;
    DeepSeekBalance.error = "DeepSeek returned HTTP 401";
    if (!badge.visible || !DeepSeekBalance.summary)
     throw Error("A failed refresh must keep the last known balance");
    if (!DeepSeekBalance.tooltipDescription.includes("HTTP 401"))
     throw Error("Tooltip must explain the failure");
    console.log("DEEPSEEK BALANCE PASSED"); Qt.quit();
   } catch (error) { console.error(error); Qt.exit(1); }
  } }
 }
}'''


class StubHandler(BaseHTTPRequestHandler):
    status = 200
    body = {"is_available": True, "balance_infos": [
        {"currency": "USD", "total_balance": "12.50", "granted_balance": "2.50",
         "topped_up_balance": "10.00"},
    ]}
    seen_authorization = None

    def do_GET(self):
        type(self).seen_authorization = self.headers.get("Authorization")
        payload = json.dumps(self.body).encode()
        self.send_response(self.status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def log_message(self, *args):
        pass


class DeepSeekBalanceHelperTests(unittest.TestCase):
    def setUp(self):
        self.server = HTTPServer(("127.0.0.1", 0), StubHandler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        self.url = "http://127.0.0.1:%d/user/balance" % self.server.server_port
        StubHandler.status, StubHandler.body = 200, DeepSeekBalanceHelperTests.balance_payload()

    @staticmethod
    def balance_payload():
        return {"is_available": True, "balance_infos": [
            {"currency": "USD", "total_balance": "12.50", "granted_balance": "2.50",
             "topped_up_balance": "10.00"},
        ]}

    def run_helper(self, **overrides):
        env = {key: value for key, value in os.environ.items() if key != "DEEPSEEK_API_KEY"}
        env.update(overrides)
        result = subprocess.run([sys.executable, str(SCRIPT), "--url", self.url],
                                env=env, text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_reads_balance_with_the_private_key(self):
        with tempfile.TemporaryDirectory() as home:
            key_dir = Path(home, ".config", "dweebo")
            key_dir.mkdir(parents=True)
            (key_dir / "deepseek-api-key").write_text("secret-key\n")
            (key_dir / "deepseek-api-key").chmod(0o600)
            data = self.run_helper(HOME=home)
        self.assertTrue(data["ok"], data)
        self.assertTrue(data["available"])
        self.assertEqual(data["balances"][0]["currency"], "USD")
        self.assertEqual(data["balances"][0]["total"], "12.50")
        self.assertGreater(data["checkedAt"], 0)
        self.assertEqual(StubHandler.seen_authorization, "Bearer secret-key")

    def test_environment_key_wins(self):
        data = self.run_helper(DEEPSEEK_API_KEY="env-key")
        self.assertTrue(data["ok"], data)
        self.assertEqual(StubHandler.seen_authorization, "Bearer env-key")

    def test_missing_key_is_reported(self):
        with tempfile.TemporaryDirectory() as home:
            data = self.run_helper(HOME=home)
        self.assertFalse(data["ok"])
        self.assertIn("API key", data["error"])

    def test_http_error_is_reported(self):
        StubHandler.status = 401
        data = self.run_helper(DEEPSEEK_API_KEY="bad")
        self.assertFalse(data["ok"])
        self.assertIn("401", data["error"])

    def test_empty_balances_are_reported(self):
        StubHandler.body = {"is_available": False, "balance_infos": []}
        data = self.run_helper(DEEPSEEK_API_KEY="key")
        self.assertFalse(data["ok"])
        self.assertIn("no balance", data["error"])


class DeepSeekBalanceBadgeTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("qs"), "Quickshell required")
    def test_badge_renders_in_the_collapsed_bar(self):
        with tempfile.TemporaryDirectory(prefix="enclosure-deepseek-balance-") as directory:
            root = Path(directory)
            for name in ("modules", "config", "assets"):
                (root / name).symlink_to(APP / name)
            for path in APP.iterdir():
                if path.suffix in (".qml", ".js") and path.name != "shell.qml":
                    (root / path.name).symlink_to(path)
            (root / "shell.qml").write_text(HARNESS)
            (root / "runtime").mkdir(mode=0o700)
            env = dict(os.environ, HOME=directory, XDG_RUNTIME_DIR=str(root / "runtime"),
                       QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                       QT_QPA_PLATFORMTHEME="basic")
            for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "DEEPSEEK_API_KEY"):
                env.pop(key, None)
            for key in ("XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME"):
                env[key] = str(root / key)
            result = subprocess.run(["qs", "-p", directory, "--no-color"], env=env,
                                    text=True, capture_output=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn("DEEPSEEK BALANCE PASSED", result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
