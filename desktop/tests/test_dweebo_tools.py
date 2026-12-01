"""Exercise the Dweebo tool MCP server offline through its direct functions."""
import base64
import importlib.util
import json
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
TOOLS_SCRIPT = ROOT / "system/apps/assistant/scripts/dweebo_tools.py"
SHELL_SHIM = ROOT / "system/apps/shell/scripts/dweebo_tools.py"


def load_module():
    spec = importlib.util.spec_from_file_location("dweebo_tools_under_test", TOOLS_SCRIPT)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class DweeboToolsTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory(prefix="dweebo-tools-")
        self.base = Path(self.temporary.name)
        self.module = load_module()
        self.module.STATE_DIR = self.base / "state"
        self.module.ASSISTANT_SKILLS = self.base / "skills"
        (self.module.ASSISTANT_SKILLS / "sample").mkdir(parents=True)
        (self.module.ASSISTANT_SKILLS / "sample" / "SKILL.md").write_text("# Sample skill\nInstructions.\n")

    def tearDown(self):
        self.temporary.cleanup()

    def test_file_tools_round_trip(self):
        module = self.module
        target = self.base / "notes.txt"
        result = module.write_file({"path": str(target), "content": "alpha\nbeta\nalpha\n"})
        self.assertFalse(result["isError"])
        payload = json.loads(result["content"][0]["text"])
        self.assertEqual(payload["bytes"], 17)
        with self.assertRaises(ValueError):
            module.edit_file({"path": str(target), "old_string": "alpha", "new_string": "gamma"})
        edited = module.edit_file({"path": str(target), "old_string": "alpha", "new_string": "gamma",
                                    "replace_all": True})
        self.assertFalse(edited["isError"])
        payload = json.loads(edited["content"][0]["text"])
        self.assertEqual(payload["replacements"], 2)
        read = module.read_file({"path": str(target)})
        payload = json.loads(read["content"][0]["text"])
        self.assertEqual(payload["total_lines"], 3)
        self.assertEqual(payload["lines"][0]["text"], "gamma")
        self.assertEqual(payload["lines"][0]["number"], 1)
        limited = module.read_file({"path": str(target), "offset": 2, "limit": 1})
        payload = json.loads(limited["content"][0]["text"])
        self.assertEqual([line["text"] for line in payload["lines"]], ["beta"])
        self.assertTrue(payload["truncated"])

    def test_write_rejects_missing_parent(self):
        with self.assertRaises(ValueError):
            self.module.write_file({"path": str(self.base / "no" / "file.txt"), "content": "x"})

    def test_glob_patterns(self):
        (self.base / "src").mkdir()
        (self.base / "src" / "main.py").write_text("print('hi')\n")
        (self.base / "src" / "main.test.py").write_text("print('test')\n")
        (self.base / "README.md").write_text("# readme\n")
        bare = self.module.glob_files({"pattern": "*.py", "path": str(self.base)})
        payload = json.loads(bare["content"][0]["text"])
        self.assertEqual(len(payload["paths"]), 2)
        recursive = self.module.glob_files({"pattern": "**/*.md", "path": str(self.base)})
        payload = json.loads(recursive["content"][0]["text"])
        self.assertEqual({Path(path).name for path in payload["paths"]}, {"README.md", "SKILL.md"})

    def test_grep_matches_and_filters(self):
        (self.base / "a.py").write_text("one hit\nno match\n")
        (self.base / "b.md").write_text("two hit\n")
        result = self.module.grep_files({"pattern": "hit", "path": str(self.base)})
        payload = json.loads(result["content"][0]["text"])
        files = sorted({match["file"] for match in payload["matches"]})
        self.assertEqual(len(files), 2)
        filtered = self.module.grep_files({"pattern": "hit", "path": str(self.base), "include": "*.py"})
        payload = json.loads(filtered["content"][0]["text"])
        self.assertEqual([Path(match["file"]).name for match in payload["matches"]], ["a.py"])

    def test_todo_write_state(self):
        result = self.module.todo_write({"todos": [
            {"content": "First step", "status": "completed"},
            {"content": "Second step", "status": "in_progress"}]})
        self.assertFalse(result["isError"])
        payload = json.loads(result["content"][0]["text"])
        state = Path(payload["state"])
        self.assertTrue(state.is_file())
        self.assertEqual(json.loads(state.read_text())["todos"][0]["status"], "completed")
        with self.assertRaises(ValueError):
            self.module.todo_write({"todos": [{"content": "x", "status": "unknown"}]})

    def test_skill_listing_and_load(self):
        listed = self.module.load_skill({})
        payload = json.loads(listed["content"][0]["text"])
        self.assertEqual(payload["skills"], ["sample"])
        loaded = self.module.load_skill({"name": "sample"})
        payload = json.loads(loaded["content"][0]["text"])
        self.assertIn("# Sample skill", payload["content"])
        with self.assertRaises(ValueError):
            self.module.load_skill({"name": "../etc"})

    def test_read_image_round_trip(self):
        raw = b"\x89PNG\r\n\x1a\n" + bytes(range(32))
        image = self.base / "pixel.png"
        image.write_bytes(raw)
        result = self.module.read_image({"path": str(image)})
        self.assertFalse(result["isError"])
        content = result["content"][0]
        self.assertEqual(content["type"], "image")
        self.assertEqual(content["mimeType"], "image/png")
        self.assertEqual(base64.b64decode(content["data"]), raw)
        with self.assertRaises(ValueError):
            self.module.read_image({"path": str(self.base / "notes.bin")})

    def test_working_directory_and_url_guard(self):
        payload = json.loads(self.module.working_directory({})["content"][0]["text"])
        self.assertIn("cwd", payload)
        with self.assertRaises(ValueError):
            self.module.web_fetch({"url": "file:///etc/passwd"})

    def test_search_parser(self):
        parser = self.module._SearchPage()
        parser.feed('<a rel="nofollow" class="result__a" href="/l/?uddg=https%3A%2F%2Fexample.com%2Fx">Example title</a>'
                    '<a class="result__snippet" href="https://example.com/x">A short snippet.</a>')
        self.assertEqual(parser.results, [
            {"title": "Example title", "url": "https://example.com/x", "snippet": "A short snippet."}])

    def test_stdio_mcp_round_trip(self):
        script = subprocess.run(
            ["python3", str(TOOLS_SCRIPT), "--mcp"], input=(
                json.dumps({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {}}) + "\n"
                + json.dumps({"jsonrpc": "2.0", "id": 2, "method": "tools/list", "params": {}}) + "\n"
                + json.dumps({"jsonrpc": "2.0", "id": 3, "method": "tools/call",
                              "params": {"name": "working_directory", "arguments": {}}}) + "\n"
                + json.dumps({"jsonrpc": "2.0", "id": 4, "method": "tools/call",
                              "params": {"name": "unknown_tool", "arguments": {}}}) + "\n"
                + "{not json\n"),
            capture_output=True, text=True, check=True, timeout=30)
        responses = [json.loads(line) for line in script.stdout.splitlines()]
        self.assertEqual(responses[0]["result"]["serverInfo"]["name"], "dweebo-tools")
        names = {tool["name"] for tool in responses[1]["result"]["tools"]}
        self.assertIn("grep", names)
        self.assertIn("todo_write", names)
        self.assertEqual(len(names), 11)
        payload = json.loads(responses[2]["result"]["content"][0]["text"])
        self.assertIn("cwd", payload)
        self.assertTrue(responses[3]["result"]["isError"])
        self.assertEqual(responses[4]["error"]["code"], -32700)

    def test_shell_shim_lists_same_tools(self):
        canonical = subprocess.run(["python3", str(TOOLS_SCRIPT)], capture_output=True, text=True, check=True)
        shim = subprocess.run(["python3", str(SHELL_SHIM)], capture_output=True, text=True, check=True)
        self.assertEqual(json.loads(shim.stdout), json.loads(canonical.stdout))


if __name__ == "__main__":
    unittest.main()
