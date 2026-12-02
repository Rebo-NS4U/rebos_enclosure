#!/usr/bin/env python3
"""Dweebo's DeepSeek-Harness-style tool set, exposed as one stdio MCP server.

Completes the assistant with the tooling the DeepSeek Harness app shows:
web search and fetch, file read/write/edit, glob, grep, a chat task list,
skill loading, image reads and the working directory. Python standard
library only, like the other Dweebo helper scripts.
"""

import base64
import fnmatch
import html.parser
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

HOME = Path.home()
ASSISTANT_SKILLS = HOME / "code/rebos-assistant/skills"
STATE_ROOT = Path(os.environ.get("XDG_STATE_HOME", str(HOME / ".local/state")))
STATE_DIR = STATE_ROOT / "rebos-assistant"
USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) Dweebo/1.0"
FETCH_BYTES = 1 * 1024 * 1024
FILE_BYTES = 5 * 1024 * 1024
IMAGE_BYTES = 10 * 1024 * 1024
SEARCH_BYTES = 512 * 1024
GLOB_LIMIT = 100
GREP_MATCHES = 250
SEARCH_RESULTS = 8
SKILL_BYTES = 100 * 1024
_SKIP_DIRS = {".git", "__pycache__", "node_modules"}
IMAGE_TYPES = {".png": "image/png", ".jpg": "image/jpeg", ".jpeg": "image/jpeg",
               ".webp": "image/webp", ".gif": "image/gif"}
STATUSES = ("pending", "in_progress", "completed")


def text_block(payload, is_error=False):
    return {"content": [{"type": "text", "text": json.dumps(payload)}], "isError": is_error}


def image_block(raw, mime):
    return {"content": [{"type": "image", "data": base64.b64encode(raw).decode(),
                         "mimeType": mime}], "isError": False}


def _optional_int(value, minimum, maximum, default):
    if value is None:
        return default
    try:
        number = int(value)
    except (TypeError, ValueError) as error:
        raise ValueError("Expected an integer") from error
    if not minimum <= number <= maximum:
        raise ValueError("Value must be between " + str(minimum) + " and " + str(maximum))
    return number


def _resolve(value):
    if not isinstance(value, str) or not value.strip():
        raise ValueError("Provide a path")
    return Path(value).expanduser().resolve()


def _require_url(value):
    if not isinstance(value, str) or not value.strip():
        raise ValueError("Provide a URL")
    parsed = urllib.parse.urlparse(value)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        raise ValueError("Only http(s) URLs are supported")
    return value


def _read_bytes(path, cap):
    if not path.is_file():
        raise ValueError("Not a file: " + str(path))
    if path.stat().st_size > cap:
        raise ValueError("File is larger than the " + str(cap) + " byte limit")
    return path.read_bytes()


def _clean_url(href):
    target = urllib.parse.parse_qs(urllib.parse.urlparse(href).query).get("uddg", [""])[0]
    return urllib.parse.unquote(target) if target else href


class _SearchPage(html.parser.HTMLParser):
    """Extract result links and snippets from DuckDuckGo lite HTML."""

    def __init__(self):
        super().__init__()
        self.results = []
        self._pending = None
        self._capture = None
        self._chunks = []

    def handle_starttag(self, tag, attrs):
        if tag != "a":
            return
        attributes = dict(attrs)
        classes = attributes.get("class", "").split()
        if "result__a" in classes:
            self._pending = {"title": "", "url": _clean_url(attributes.get("href", "")), "snippet": ""}
            self._capture = "title"
            self._chunks = []
        elif "result__snippet" in classes:
            self._capture = "snippet"
            self._chunks = []

    def handle_data(self, data):
        if self._capture:
            self._chunks.append(data)

    def handle_endtag(self, tag):
        if tag != "a" or not self._capture:
            return
        text = " ".join("".join(self._chunks).split())
        if self._capture == "title" and self._pending is not None:
            self._pending["title"] = text
        elif self._capture == "snippet" and self._pending is not None:
            self._pending["snippet"] = text
            if self._pending["title"] and self._pending["url"]:
                self.results.append(self._pending)
            self._pending = None
        self._capture = None


def web_search(arguments):
    query = str(arguments.get("query") or "").strip()
    if not query or len(query) > 2000:
        raise ValueError("Provide a nonempty query of at most 2000 characters")
    limit = _optional_int(arguments.get("max_results"), 1, SEARCH_RESULTS, SEARCH_RESULTS)
    endpoint = os.environ.get("DWEEBO_SEARCH_URL", "https://html.duckduckgo.com/html/")
    url = endpoint + ("&" if "?" in endpoint else "?") + urllib.parse.urlencode({"q": query})
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=10) as response:
        page = response.read(SEARCH_BYTES).decode("utf-8", errors="replace")
    parser = _SearchPage()
    parser.feed(page)
    return text_block({"query": query, "results": parser.results[:limit]})


def web_fetch(arguments):
    url = _require_url(arguments.get("url"))
    max_bytes = _optional_int(arguments.get("max_bytes"), 1, FETCH_BYTES, FETCH_BYTES)
    request = urllib.request.Request(url, headers={
        "User-Agent": USER_AGENT,
        "Accept": "text/html,text/plain,application/json,application/xml;q=0.9,*/*;q=0.5",
    })
    with urllib.request.urlopen(request, timeout=15) as response:
        content_type = (response.headers.get("Content-Type") or "").split(";")[0].strip().lower()
        data = response.read(max_bytes + 1)
    if content_type and not content_type.startswith(
            ("text/", "application/json", "application/xml", "application/javascript", "application/xhtml")):
        return text_block({"error": "Non-text content: " + content_type, "url": url}, True)
    truncated = len(data) > max_bytes
    return text_block({"url": url, "content_type": content_type, "truncated": truncated,
                       "content": data[:max_bytes].decode("utf-8", errors="replace")})


def read_file(arguments):
    path = _resolve(arguments.get("path"))
    offset = _optional_int(arguments.get("offset"), 1, 1 << 30, 1)
    limit = _optional_int(arguments.get("limit"), 1, 2000, 2000)
    raw = _read_bytes(path, FILE_BYTES)
    if b"\x00" in raw[:8192]:
        raise ValueError("Binary file: " + str(path))
    lines = raw.decode("utf-8", errors="replace").splitlines()
    start = max(offset, 1)
    page = lines[start - 1:start - 1 + limit]
    return text_block({"path": str(path), "offset": start, "limit": limit,
                       "total_lines": len(lines),
                       "truncated": start - 1 + len(page) < len(lines),
                       "lines": [{"number": start + index, "text": line}
                                 for index, line in enumerate(page)]})


def write_file(arguments):
    path = _resolve(arguments.get("path"))
    content = arguments.get("content")
    if not isinstance(content, str):
        raise ValueError("Provide string content")
    if not path.parent.is_dir():
        raise ValueError("Parent directory does not exist: " + str(path.parent))
    path.write_text(content)
    return text_block({"path": str(path), "bytes": len(content.encode("utf-8"))})


def edit_file(arguments):
    path = _resolve(arguments.get("path"))
    old, new = arguments.get("old_string"), arguments.get("new_string")
    if not isinstance(old, str) or old == "":
        raise ValueError("Provide a nonempty old_string")
    if not isinstance(new, str):
        raise ValueError("Provide a string new_string")
    raw = _read_bytes(path, FILE_BYTES)
    if b"\x00" in raw[:8192]:
        raise ValueError("Binary file: " + str(path))
    text = raw.decode("utf-8", errors="replace")
    matches = text.count(old)
    if matches == 0:
        raise ValueError("old_string not found in " + str(path))
    if arguments.get("replace_all") is not True and matches > 1:
        raise ValueError("old_string appears " + str(matches) + " times; pass replace_all or a longer string")
    path.write_text(text.replace(old, new))
    return text_block({"path": str(path), "replacements": matches if arguments.get("replace_all") is True else 1})


def glob_files(arguments):
    pattern = str(arguments.get("pattern") or "").strip()
    if not pattern:
        raise ValueError("Provide a glob pattern")
    root = _resolve(arguments.get("path") or ".")
    if not root.is_dir():
        raise ValueError("Not a directory: " + str(root))
    if "**" in pattern or "/" in pattern:
        iterator = root.glob(pattern)
    else:
        iterator = root.rglob(pattern)
    files = sorted((path for path in iterator if path.is_file()),
                   key=lambda path: path.stat().st_mtime, reverse=True)
    truncated = len(files) > GLOB_LIMIT
    return text_block({"pattern": pattern, "root": str(root), "count": len(files),
                       "truncated": truncated,
                       "paths": [str(path) for path in files[:GLOB_LIMIT]]})


def _file_matches(path, compiled):
    try:
        raw = path.read_bytes()
    except OSError:
        return []
    if b"\x00" in raw[:8192] or len(raw) > FILE_BYTES:
        return []
    return [{"file": str(path), "line": number, "text": line[:500]}
            for number, line in enumerate(raw.decode("utf-8", errors="replace").splitlines(), start=1)
            if compiled.search(line)]


def grep_files(arguments):
    pattern = str(arguments.get("pattern") or "")
    if not pattern:
        raise ValueError("Provide a search pattern")
    try:
        compiled = re.compile(pattern)
    except re.error as error:
        raise ValueError("Invalid pattern: " + str(error)) from error
    root = _resolve(arguments.get("path") or ".")
    if not root.is_dir():
        raise ValueError("Not a directory: " + str(root))
    include = str(arguments.get("include") or "").strip() or None
    matches = []
    for current, dirs, files in os.walk(root):
        dirs[:] = [name for name in dirs if name not in _SKIP_DIRS]
        for name in sorted(files):
            if include and not fnmatch.fnmatch(name, include):
                continue
            matches.extend(_file_matches(Path(current) / name, compiled))
            if len(matches) >= GREP_MATCHES:
                return text_block({"pattern": pattern, "truncated": True,
                                   "matches": matches[:GREP_MATCHES]})
    return text_block({"pattern": pattern, "truncated": False, "matches": matches})


def todo_write(arguments):
    todos = arguments.get("todos")
    if not isinstance(todos, list) or not todos:
        raise ValueError("Provide a nonempty todos list")
    cleaned = []
    for item in todos:
        if not isinstance(item, dict) or not isinstance(item.get("content"), str) or not item["content"].strip():
            raise ValueError("Each todo needs a content string")
        if item.get("status") not in STATUSES:
            raise ValueError("Unknown status; use " + ", ".join(STATUSES))
        cleaned.append({"content": item["content"], "status": item["status"]})
    STATE_DIR.mkdir(parents=True, exist_ok=True)
    key = re.sub(r"[^a-zA-Z0-9_-]", "_", os.environ.get("DWEEBO_CHANNEL", "default"))
    state = STATE_DIR / ("dweebo-todos-" + (key[:48] or "default") + ".json")
    state.write_text(json.dumps({"todos": cleaned, "updated_at": int(time.time())}, indent=2) + "\n")
    return text_block({"todos": cleaned, "state": str(state)})


def load_skill(arguments):
    name = str(arguments.get("name") or "").strip()
    if not name:
        return text_block({"skills": sorted(path.name for path in ASSISTANT_SKILLS.iterdir()
                                            if (path / "SKILL.md").is_file())})
    if "/" in name or "\\" in name or ".." in name:
        raise ValueError("Invalid skill name")
    path = ASSISTANT_SKILLS / name / "SKILL.md"
    if not path.is_file():
        raise ValueError("Unknown skill: " + name)
    return text_block({"name": name, "path": str(path),
                       "content": path.read_text()[:SKILL_BYTES]})


def read_image(arguments):
    path = _resolve(arguments.get("path"))
    mime = IMAGE_TYPES.get(path.suffix.lower())
    if not mime:
        raise ValueError("Unsupported image type: " + path.suffix)
    return image_block(_read_bytes(path, IMAGE_BYTES), mime)


def working_directory(arguments):
    return text_block({"cwd": os.getcwd(), "home": str(HOME),
                       "channel": os.environ.get("DWEEBO_CHANNEL", "default")})


def _schema(properties, required):
    return {"type": "object", "properties": properties, "required": required,
            "additionalProperties": False}


TOOLS = [
    {"name": "web_search", "handler": web_search, "annotations": {"readOnlyHint": True},
     "description": "Search the web and return page titles, URLs and excerpts for the query.",
     "inputSchema": _schema({
         "query": {"type": "string", "minLength": 1, "maxLength": 2000},
         "max_results": {"type": "integer", "minimum": 1, "maximum": SEARCH_RESULTS}}, ["query"])},
    {"name": "web_fetch", "handler": web_fetch, "annotations": {"readOnlyHint": True},
     "description": "Fetch the text content of an HTTP(S) URL.",
     "inputSchema": _schema({
         "url": {"type": "string", "minLength": 1},
         "max_bytes": {"type": "integer", "minimum": 1, "maximum": FETCH_BYTES}}, ["url"])},
    {"name": "read_file", "handler": read_file, "annotations": {"readOnlyHint": True},
     "description": "Read a UTF-8 text file with line numbers; offset is the first 1-based line.",
     "inputSchema": _schema({
         "path": {"type": "string", "minLength": 1},
         "offset": {"type": "integer", "minimum": 1},
         "limit": {"type": "integer", "minimum": 1, "maximum": 2000}}, ["path"])},
    {"name": "write_file", "handler": write_file, "annotations": {"destructiveHint": True},
     "description": "Create or fully replace a UTF-8 text file.",
     "inputSchema": _schema({
         "path": {"type": "string", "minLength": 1},
         "content": {"type": "string"}}, ["path", "content"])},
    {"name": "edit_file", "handler": edit_file, "annotations": {"destructiveHint": True},
     "description": "Edit a file by replacing literal text; pass replace_all to replace every occurrence.",
     "inputSchema": _schema({
         "path": {"type": "string", "minLength": 1},
         "old_string": {"type": "string", "minLength": 1},
         "new_string": {"type": "string"},
         "replace_all": {"type": "boolean"}}, ["path", "old_string", "new_string"])},
    {"name": "glob", "handler": glob_files, "annotations": {"readOnlyHint": True},
     "description": "Find files whose paths match a glob pattern; a pattern without a separator matches the basename at any depth.",
     "inputSchema": _schema({
         "pattern": {"type": "string", "minLength": 1},
         "path": {"type": "string"}}, ["pattern"])},
    {"name": "grep", "handler": grep_files, "annotations": {"readOnlyHint": True},
     "description": "Search file contents with a regular expression; returns matching lines with numbers grouped by file.",
     "inputSchema": _schema({
         "pattern": {"type": "string", "minLength": 1},
         "path": {"type": "string"},
         "include": {"type": "string"}}, ["pattern"])},
    {"name": "todo_write", "handler": todo_write,
     "description": "Record and update the task list for the current chat.",
     "inputSchema": _schema({"todos": {
         "type": "array", "minItems": 1, "items": {"type": "object",
             "properties": {"content": {"type": "string", "minLength": 1},
                            "status": {"type": "string", "enum": list(STATUSES)}},
             "required": ["content", "status"], "additionalProperties": False}}}, ["todos"])},
    {"name": "skill", "handler": load_skill, "annotations": {"readOnlyHint": True},
     "description": "Load a Dweebo skill's instructions by name; with no name, list available skills.",
     "inputSchema": _schema({"name": {"type": "string"}}, [])},
    {"name": "read_image", "handler": read_image, "annotations": {"readOnlyHint": True},
     "description": "Read a PNG/JPEG/WebP/GIF file as an image.",
     "inputSchema": _schema({"path": {"type": "string", "minLength": 1}}, ["path"])},
    {"name": "working_directory", "handler": working_directory, "annotations": {"readOnlyHint": True},
     "description": "Report the working directory, home and chat channel.",
     "inputSchema": _schema({}, [])},
]


def _result(request):
    method = request.get("method")
    params = request.get("params") or {}
    if method == "initialize":
        return {"protocolVersion": params.get("protocolVersion", "2024-11-05"),
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "dweebo-tools", "version": "1.0.0"}}
    if method == "ping":
        return {}
    if method == "tools/list":
        return {"tools": [{key: value for key, value in tool.items() if key != "handler"}
                          for tool in TOOLS]}
    if method == "tools/call":
        tool = next((item for item in TOOLS if item["name"] == params.get("name")), None)
        if tool is None:
            raise ValueError("Unknown tool: " + str(params.get("name")))
        arguments = params.get("arguments")
        return tool["handler"](arguments if isinstance(arguments, dict) else {})
    raise ValueError("Unknown method: " + str(method))


def serve_mcp():
    for line in sys.stdin:
        try:
            request = json.loads(line)
        except (ValueError, UnicodeDecodeError):
            print(json.dumps({"jsonrpc": "2.0", "id": None,
                              "error": {"code": -32700, "message": "Invalid JSON request"}}), flush=True)
            continue
        if not isinstance(request, dict) or "id" not in request:
            continue
        response = {"jsonrpc": "2.0", "id": request["id"]}
        try:
            response["result"] = _result(request)
        except (ValueError, OSError, urllib.error.URLError, UnicodeError) as error:
            if request.get("method") == "tools/call":
                response["result"] = text_block({"error": str(error)}, True)
            else:
                response["error"] = {"code": -32601, "message": str(error)}
        print(json.dumps(response), flush=True)


if __name__ == "__main__":
    if "--mcp" in sys.argv:
        serve_mcp()
    else:
        print(json.dumps({"tools": [tool["name"] for tool in TOOLS]}))
