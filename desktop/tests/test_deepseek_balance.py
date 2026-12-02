"""Read the DeepSeek balance helper and render its assistant control offscreen."""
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

APP = Path(__file__).resolve().parents[2] / 'system/apps/assistant'
SHELL = Path(__file__).resolve().parents[2] / 'system/apps/shell'
SCRIPT = APP / 'scripts/deepseek_balance.py'

BAR_HARNESS = '''import QtQuick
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
    if (tester.findChild(bar, "deepseek-balance"))
     throw Error("The DeepSeek balance must not render in the bar");
    if (!tester.findChild(bar, "bar-controls"))
     throw Error("The collapsed bar did not finish rendering");
    console.log("DEEPSEEK BALANCE BAR PASSED"); Qt.quit();
   } catch (error) { console.error(error); Qt.exit(1); }
  } }
 }
}'''

ASSISTANT_HARNESS = '''import QtQuick
import QtTest
import Quickshell
import qs.config
import qs.modules.globals
import qs.modules.services
import qs.modules.sidebar
ShellRoot {
 FloatingWindow { visible: true; implicitWidth: 1280; implicitHeight: 1000
  Item { id: host; width: 640; height: 950 }
  TestCase { id: tester; when: false }
  Timer { interval: 900; running: true; onTriggered: {
   try {
    Config.animDuration = 0;
    Config.ai.enabled = true;
    Config.ai.sidebarEnabled = true;
    Ai.sessions = [];
    Ai.activeSession = Ai;
    Ai.sessionsReady = true;
    DeepSeekBalance.loading = false;
    DeepSeekBalance.failed = false;
    DeepSeekBalance.error = "";
    DeepSeekBalance.currency = "USD";
    DeepSeekBalance.total = "2.64";
    DeepSeekBalance.granted = "0.00";
    DeepSeekBalance.available = true;
    DeepSeekBalance.checkedAt = 1700000000;
    GlobalStates.assistantScreenName = Quickshell.screens[0].name;
    GlobalStates.assistantVisible = true;
    const component = Qt.createComponent("modules/sidebar/AssistantSidebar.qml");
    if (component.status !== Component.Ready) throw Error(component.errorString());
    const sidebar = component.createObject(host, {targetScreen: Quickshell.screens[0], tiled: true});
    if (!sidebar) throw Error("Could not create AssistantSidebar");
    Ai.activeSession.currentAgentId = "deepseek";
    tester.wait(300);
    const chip = tester.findChild(sidebar, "assistantDeepSeekBalance");
    if (!chip) throw Error("The assistant is missing the DeepSeek balance");
    if (!chip.visible) throw Error("The assistant balance must show for DeepSeek");
    if (chip.text !== "$2.64") throw Error("Wrong assistant balance: " + chip.text);
    if (!DeepSeekBalance.tooltipDescription.includes("USD 2.64 total"))
     throw Error("Tooltip omits the balance: " + DeepSeekBalance.tooltipDescription);
    if (DeepSeekBalance.tooltipDescription.includes("0.00 granted"))
     throw Error("Tooltip must omit an unused grant");
    Ai.activeSession.currentAgentId = "codex";
    tester.wait(50);
    if (chip.visible) throw Error("The DeepSeek balance must hide for other backends");
    Ai.activeSession.currentAgentId = "deepseek";
    DeepSeekBalance.total = "";
    tester.wait(50);
    if (!chip.visible || chip.text !== "unavailable")
     throw Error("A missing balance must remain visible and explain itself");
    console.log("DEEPSEEK BALANCE ASSISTANT PASSED"); Qt.quit();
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


class DeepSeekBalancePlacementTests(unittest.TestCase):
    def run_qml(self, app, harness, marker, extra_dirs=()):
        with tempfile.TemporaryDirectory(prefix="enclosure-deepseek-balance-") as directory:
            root = Path(directory)
            for name in ("modules", "config", "assets", *extra_dirs):
                (root / name).symlink_to(app / name)
            for path in app.iterdir():
                if path.suffix in (".qml", ".js") and path.name != "shell.qml":
                    (root / path.name).symlink_to(path)
            (root / "shell.qml").write_text(harness)
            (root / "runtime").mkdir(mode=0o700)
            env = dict(os.environ, HOME=directory, XDG_RUNTIME_DIR=str(root / "runtime"),
                       QT_QPA_PLATFORM="offscreen", QT_QUICK_BACKEND="software",
                       QT_QPA_PLATFORMTHEME="basic", PYTHONDONTWRITEBYTECODE="1")
            for key in ("DISPLAY", "WAYLAND_DISPLAY", "DBUS_SESSION_BUS_ADDRESS", "DEEPSEEK_API_KEY"):
                env.pop(key, None)
            for key in ("XDG_CONFIG_HOME", "XDG_CACHE_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME"):
                env[key] = str(root / key)
            result = subprocess.run(["qs", "-p", directory, "--no-color"], env=env,
                                    text=True, capture_output=True, timeout=30)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertIn(marker, result.stdout + result.stderr)

    @unittest.skipUnless(shutil.which("qs"), "Quickshell required")
    def test_bar_has_no_balance_badge(self):
        self.run_qml(SHELL, BAR_HARNESS, "DEEPSEEK BALANCE BAR PASSED")

    @unittest.skipUnless(shutil.which("qs"), "Quickshell required")
    def test_assistant_shows_balance_for_deepseek(self):
        self.run_qml(APP, ASSISTANT_HARNESS, "DEEPSEEK BALANCE ASSISTANT PASSED",
                     extra_dirs=("scripts",))


if __name__ == "__main__":
    unittest.main()
