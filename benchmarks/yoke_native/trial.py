"""Real tool executions, scripted provider, no model credentials."""
import hashlib
import json
import sys
import subprocess
import tempfile
import threading
from http.server import BaseHTTPRequestHandler
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from terminal_trial import run

enc = None
if "--bytes-only" not in sys.argv:
    import tiktoken
    enc = tiktoken.get_encoding("o200k_base")
build = Path(sys.argv[1]).resolve()
target = "mcp_ragex_graph_stats"
version = json.loads((build / "version.json").read_text())["version"]
total, prefixed = {"0.31.1": (123, 102), "0.36.1": (133, 111), "0.40.0": (134, 112)}[version]


def compact(data):
    return json.dumps(data, separators=(",", ":"), ensure_ascii=False)


def trial(workspace, mode, deny):
    native = mode == "native"
    actions = [("search_ragex", {"keywords": ["graph_stats"]}),
               ("invoke_ragex", {"target": "ragex__graph_stats", "params": {}})] if native else [(target, {})]
    rows, errors = [], []
    finished = threading.Event()
    home = workspace / "home"
    home.mkdir(parents=True)
    if deny:
        (workspace / ".yoke").mkdir()
        (workspace / ".yoke/config.json").write_text(compact({"tool_permissions": {target: "deny"}}))

    class Provider(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            raw = self.rfile.read(int(self.headers["Content-Length"])).decode()
            data = json.loads(raw)
            names = [t["function"]["name"] for t in data["tools"]]
            if not native and not deny and not rows:
                (home / "tools.json").write_text(compact({"tools": data["tools"]}))
            outputs = [m["content"] for m in data["messages"] if m["role"] == "tool"]
            i = len(rows)
            rows.append(dict(tools=len(names), bytes=len(raw.encode()), tokens=len(enc.encode_ordinary(raw)) if enc else None))
            print(mode, deny, rows[-1], file=sys.stderr)
            if (len(names) != (total - prefixed + 3 if native else total) or
                    sum(n.startswith("mcp_ragex_") for n in names) != (0 if native else prefixed)):
                errors.append("unexpected catalogue")
            if native and version in ("0.36.1", "0.40.0"):
                assert not any("DEFERRED RAGEX TOOL ACCESS" in str(m.get("content", ""))
                           for m in data["messages"] if m["role"] == "system")
            if i == len(actions) and outputs:
                rows[-1]["output_sha256"] = hashlib.sha256(str(outputs[-1]).encode()).hexdigest()
            if i:
                expected = ("ragex__graph_stats" if native and i == 1 else
                            "execution denied by configuration policy" if deny else "node_count")
                if deny and i == len(actions) and (target not in str(outputs) or "node_count" in str(outputs)):
                    errors.append("expected denial for the concrete tool")
                if len(outputs) != i or expected not in str(outputs[-1]):
                    errors.append("unexpected result: " + str(outputs)[-350:])
            msg = {"role": "assistant", "content": "Complete"}
            if not errors and i < len(actions):
                name, args = actions[i]
                assert name in names
                msg.update(content=None, tool_calls=[{"id": f"call_{i}", "type": "function",
                           "function": {"name": name, "arguments": compact(args)}}])
            payload = compact({"id": "trial", "object": "chat.completion",
                               "choices": [{"index": 0, "message": msg,
                                            "finish_reason": "tool_calls" if "tool_calls" in msg else "stop"}],
                               "usage": {"prompt_tokens": 1, "completion_tokens": 1, "total_tokens": 2}}).encode()
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(payload)))
            self.end_headers()
            self.wfile.write(payload)
            if "tool_calls" not in msg:
                finished.set()

    result = run(build / mode, workspace, home, Provider, "Report the current Ragex graph statistics.",
               None, [], finished, errors, rows, len(actions) + 1)
    if not native and not deny:
        subprocess.run(["elixir", "-pa", str(build / "trial"), Path(__file__).with_name("ranking.exs"),
                        home / "tools.json"], check=True, stdout=sys.stderr)
    return result


with tempfile.TemporaryDirectory(dir="/tmp", prefix="gy-") as tmp:
    report = {}
    for policy in ("allow", "deny"):
        report[policy] = {mode: trial(Path(tmp) / policy / mode, mode, policy == "deny")
                          for mode in ("original", "native")}
        arms = report[policy]
        assert arms["original"][-1]["output_sha256"] == arms["native"][-1]["output_sha256"], arms
    print(json.dumps(report, indent=2))
