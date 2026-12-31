"""Run deferred calls in one turn against the disposable v0.40.0 build."""
import json
import shlex
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler
from pathlib import Path

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent))
from terminal_trial import run

build = Path(sys.argv[1]).resolve()
denied = "mcp_ragex_view"
done = threading.Event()
rows, errors = [], []


class Provider(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_POST(self):
        data = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        names = {t["function"]["name"] for t in data["tools"]}
        if "invoke_ragex" not in names or any(n.startswith("mcp_ragex_") for n in names):
            errors.append("expected deferred tools")
        msg = {"role": "assistant", "content": "Complete"}
        if not rows:
            args = json.dumps({"target": "ragex__graph_stats", "params": {}})
            msg.update(content=None, tool_calls=[
                {"id": key, "type": "function",
                 "function": {"name": "invoke_ragex", "arguments": args}}
                for key in ("first", "second")])
            msg["tool_calls"].insert(1, {
                "id": "blocked", "type": "function",
                "function": {"name": "invoke_ragex", "arguments": json.dumps({
                    "target": "ragex__view", "params": {"path": "fixture.txt"}})}})
        else:
            outputs = [m for m in data["messages"] if m["role"] == "tool"]
            if ([m["tool_call_id"] for m in outputs] != ["first", "blocked", "second"]
                    or any("node_count" not in m["content"] for m in outputs[::2])
                    or denied not in outputs[1]["content"]
                    or "execution denied by configuration policy" not in outputs[1]["content"]
                    or "fixture-marker" in outputs[1]["content"]):
                errors.append("missing or misordered graph statistics")
        rows.append(len(names))
        reason = "tool_calls" if "tool_calls" in msg else "stop"
        payload = json.dumps({"id": "batch", "object": "chat.completion",
                              "choices": [{"index": 0, "message": msg, "finish_reason": reason}],
                              "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2}}).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)
        if reason == "stop":
            done.set()


with tempfile.TemporaryDirectory(dir="/tmp", prefix="gy-batch-") as tmp:
    workspace = Path(tmp)
    home = workspace / "home"
    home.mkdir()
    (workspace / ".yoke").mkdir()
    (workspace / ".yoke/config.json").write_text(json.dumps({"tool_permissions": {denied: "deny"}}))
    (workspace / "fixture.txt").write_text("fixture-marker")
    launcher = workspace / "traced"
    script = (build / "native").read_text()
    launcher.write_text(script.replace(" -e ", " -r " + shlex.quote(str(here / "trace_calls.exs")) + " -e ", 1))
    launcher.chmod(0o700)
    run(launcher, workspace, home, Provider, "Report graph statistics twice.",
        None, [], done, errors, rows, 2)
    spans = {}
    for line in (workspace / "calls.log").read_text().splitlines():
        pid, event, timestamp = line.split()
        spans.setdefault(pid, {})[event] = int(timestamp)
    print(spans)
    assert len(spans) == 2
    assert max(s["start"] for s in spans.values()) < min(s["stop"] for s in spans.values())
    print("PASS: overlapping Ragex handlers with a denied middle call and ordered results")
