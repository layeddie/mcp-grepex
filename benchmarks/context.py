"""Offline comparison using a real Yoke REPL and scripted loopback completions."""
import json
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler
from pathlib import Path

import tiktoken
from terminal_trial import run

ROOT = Path(__file__).resolve().parents[1]
ENC = tiktoken.get_encoding("o200k_base")
BINARY = Path(sys.argv[1]).resolve()
CAPTURE = Path(sys.argv[3]) if sys.argv[2:3] == ["--capture-ragex"] else None
COUNT = int(sys.argv[2]) if len(sys.argv) > 2 and not CAPTURE else 1
assert COUNT in (1, 2, 5)
PROMPT = "Call the trace_modules fixture with message sample and report its answer."
if COUNT > 1:
    PROMPT = f"Call the trace_modules fixture {COUNT} times with messages sample1 through sample{COUNT} and report each answer."
PREFIX = "mcp_bench_"


def compact(data):
    return json.dumps(data, separators=(",", ":"), ensure_ascii=False)


def measure(data):
    return [len(data.encode()), len(ENC.encode_ordinary(data))]


def trial(proxy, workspace):
    rows = []
    errors = []
    finished = threading.Event()
    actions = [("search_mcp_tool", {"keywords": ["trace_modules"]})] if proxy else []
    messages = ["sample"] if COUNT == 1 else [f"sample{i+1}" for i in range(COUNT)]
    actions = actions[:int(proxy)] + [
        ("invoke_this_tool", {"target": "bench__trace_modules", "params": {"message": msg}})
        if proxy else ("trace_modules", {"message": msg}) for msg in messages]
    expected = (["bench__trace_modules"] if proxy else []) + ["trace_modules: " + msg for msg in messages]

    if CAPTURE:
        actions = []

    class Provider(BaseHTTPRequestHandler):
        def log_message(self, *_):
            pass

        def do_POST(self):
            raw = self.rfile.read(int(self.headers["Content-Length"])).decode()
            data = json.loads(raw)
            tools = data.get("tools", [])
            external = [t for t in tools if t["function"]["name"].startswith(PREFIX)]
            base = [t for t in tools if t not in external]
            ragex = [t for t in base if "ragex" in t["function"]["name"]]
            i = len(rows)
            outputs = [m["content"] for m in data["messages"] if m["role"] == "tool"]
            row = dict(ragex_count=len(ragex), ragex=measure(compact(ragex)), tools=len(tools), external=len(external), request=measure(raw),
                       catalogue=measure(compact(tools)), added=measure(compact(external)),
                       base=measure(compact(base)), messages=measure(compact(data["messages"])))
            rows.append(row)
            print("proxy" if proxy else "direct", row, file=sys.stderr, flush=True)
            if CAPTURE:
                # Private, disposable input for offline replay. Never store raw prompts in git.
                with (CAPTURE / (workspace.name + ".json")).open("x") as out:
                    out.write(raw)
            if len(external) != (3 if proxy else 0 if CAPTURE else 100):
                errors.append("unexpected external catalogue")
            if i and (len(outputs) != i or not outputs or expected[i-1] not in str(outputs[-1])):
                errors.append("unexpected tool result: " + str(outputs)[-180:])
            msg = {"role": "assistant", "content": "Benchmark complete"}
            if not errors and i < len(actions):
                name, args = actions[i]
                msg.update(content=None, tool_calls=[{"id": f"call_{i}", "type": "function",
                           "function": {"name": PREFIX + name, "arguments": compact(args)}}])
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

    workspace.mkdir()
    home = workspace.parent / ("home" + workspace.name)
    home.mkdir()
    command = [sys.executable, str(ROOT / "benchmarks/fixture.py"), "bench", "--catalogue"]
    if proxy:
        config = workspace / "fixture.json"
        config.write_text(compact({"mcpServers": {"bench": {"command": command[0], "args": command[1:]}}}))
        command = [str(ROOT / "mcp-grepex"), "--config", str(config)]
    return run(BINARY, workspace, home, Provider,
               "Find callers of Example.run/1 in this project." if CAPTURE else PROMPT,
               command if proxy or not CAPTURE else None, [PREFIX + action[0] for action in actions],
               finished, errors, rows, len(actions) + 1)


with tempfile.TemporaryDirectory(dir="/private/tmp", prefix="mg-") as tmp:
    results = {mode: trial(mode == "proxy", Path(tmp) / mode) for mode in ("direct", "proxy")}
    assert results["direct"][0]["base"] == results["proxy"][0]["base"]
    print(json.dumps(results, indent=2))
