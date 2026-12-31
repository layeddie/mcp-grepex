"""Offline wire checks for all three transports. No external services."""

import json
import os
import pathlib
import queue
import signal
import subprocess
import sys
import tempfile
import threading
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

signal.alarm(30)
events = queue.Queue()
changed = threading.Event()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        assert self.headers["Authorization"] == "Bearer test-only"
        self.send_response(200)
        self.send_header("Content-Type", "text/event-stream")
        self.end_headers()
        self.wfile.write(b"event: endpoint\ndata: /messages\n\n")
        self.wfile.flush()
        while (payload := events.get()) is not None:
            self.wfile.write(b"event: message\ndata: " + payload + b"\n\n")
            self.wfile.flush()

    def do_POST(self):
        assert self.headers["Authorization"] == "Bearer test-only"
        req = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        method = req["method"]
        if self.path != "/messages" and method != "initialize":
            assert self.headers["Mcp-Session-Id"] == "session1"
        if method == "initialize":
            result = {
                "protocolVersion": "2025-11-25",
                "capabilities": {"tools": {}},
                "serverInfo": {"name": "test", "version": "1"},
            }
        elif method == "tools/list":
            result = {
                "tools": [
                    {
                        "name": "echo",
                        "description": "Repeat message",
                        "inputSchema": {"type": "object"},
                        "annotations": {"destructiveHint": True},
                    }
                ]
            }
            if self.path == "/http" and changed.is_set():
                result["tools"].append(
                    {"name": "fresh", "inputSchema": {"type": "object"}}
                )
        elif method == "tools/call":
            result = {
                "content": [
                    {"type": "text", "text": req["params"]["arguments"]["message"]}
                ]
            }
        else:
            result = {}
        payload = json.dumps(
            {"jsonrpc": "2.0", "id": req.get("id"), "result": result}
        ).encode()
        if self.path == "/messages" or "id" not in req:
            self.send_response(202)
            self.end_headers()
            if "id" in req:
                events.put(payload)
            return
        self.send_response(200)
        self.send_header("Mcp-Session-Id", "session1")
        if self.path == "/stream":
            self.send_header("Content-Type", "text/event-stream")
            payload = b"event: message\ndata: " + payload + b"\n\n"
        else:
            self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)


server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
threading.Thread(target=server.serve_forever, daemon=True).start()
exe = str(pathlib.Path("mcp-grepex").resolve())
with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    cfg = root / "config.json"
    servers = {
        key: {
            "url": f"http://127.0.0.1:{server.server_port}/{key}",
            "type": kind,
            "headers": {"Authorization": "Bearer test-only"},
            "description": "Test service",
        }
        for key, kind in [("http", "http"), ("stream", "http"), ("sse", "sse")]
    }
    child = root / "child.py"
    child.write_text(
        """import os
assert 'GREPEX_PARENT_SECRET' not in os.environ
assert os.environ['MY_VAR']=='literal'
"""
        + pathlib.Path("benchmarks/fixture.py").read_text()
    )
    servers["local"] = {
        "command": sys.executable,
        "args": [str(child), "local"],
        "env": {"MY_VAR": "literal"},
    }
    cfg.write_text(
        json.dumps(
            {
                "mcpServers": servers,
                "settings": {
                    "refresh_interval": 2,
                    "threshold": 2,
                    "handshake_timeout": 4,
                    "index_dir": "index",
                },
            }
        )
    )
    with subprocess.Popen(
        [exe, "--config", str(cfg), "--call-log"],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        text=True,
        env=dict(os.environ, GREPEX_PARENT_SECRET="hidden"),
    ) as proc:

        def rpc(method, params, ident=1):
            print(
                json.dumps(
                    dict(
                        jsonrpc="2.0",
                        method=method,
                        params=params,
                        **({"id": ident} if ident else {}),
                    )
                ),
                file=proc.stdin,
                flush=True,
            )
            if ident:
                return json.loads(proc.stdout.readline())["result"]

        def call(name, **args):
            return rpc("tools/call", {"name": name, "arguments": args})["content"][0][
                "text"
            ]

        rpc("initialize", {"protocolVersion": "2025-11-25"})
        rpc("notifications/initialized", {}, None)
        tools = rpc("tools/list", {})["tools"]
        status = json.loads(call("check_mcp_status"))
        print(status, flush=True)
        assert all(v["status"] == "ready" for v in status.values())
        assert len(tools) == 3 and "Test service" in tools[0]["description"]
        result = json.loads(call("search_mcp_tool", keywords=["echo"]))
        assert result["kind"] == "over_threshold" and not result["hits"]
        for key in servers:
            assert call(
                "invoke_this_tool", target=key + "__echo", params={"message": "test"}
            ).endswith("test")
        assert json.loads(call("search_mcp_tool", keywords=["echo"], service="http"))[
            "hits"
        ][0]["destructive"]
        assert (
            json.loads(call("search_mcp_tool", keywords=["unknown", "echo"]))[
                "keyword_hits"
            ]["echo"]
            == 4
        )
        assert "services" in json.loads(call("search_mcp_tool", keywords=[]))
        assert len(list((root / "index").glob("*.jsonl"))) == 4
        logs = [
            json.loads(line)
            for line in (root / "call_log.jsonl").read_text().splitlines()
        ]
        assert [l["kind"] for l in logs[:2]] == ["startup", "session"]
        assert any(l.get("outcome", {}).get("branch") == "partial" for l in logs)
        assert all("seq" in l for l in logs)
        assert (
            json.loads((root / "index/_status.json").read_text())["servers"]["http"][
                "state"
            ]
            == "live"
        )
        for file in list((root / "index").iterdir()) + [root / "call_log.jsonl"]:
            assert "test-only" not in file.read_text()
        # A tool change must update the on-disk index and notify the downstream host.
        assert (
            call(
                "invoke_this_tool", target="local__echo", params={"message": "北京 🐝"}
            )
            == "local: 北京 🐝"
        )
        call("invoke_this_tool", target="local__echo", params={"message": "refresh"})
        assert (
            json.loads(proc.stdout.readline())["method"]
            == "notifications/tools/list_changed"
        )
        assert len((root / "index/local.jsonl").read_text().splitlines()) == 3
        changed.set()
        assert (
            json.loads(proc.stdout.readline())["method"]
            == "notifications/tools/list_changed"
        )
        assert len((root / "index/http.jsonl").read_text().splitlines()) == 2
        assert (
            json.loads(call("search_mcp_tool", keywords=["fresh"]))["hits"][0]["target"]
            == "http__fresh"
        )
        proc.stdin.close()
        assert proc.wait(timeout=5) == 0
    events.put(None)
    cfg.write_text('{"mcpServers":{},"settings":{"typo":1}}')
    invalid = subprocess.run(
        [exe, "--config", str(cfg)], capture_output=True, check=False
    )
    assert invalid.returncode == 2 and b"typo" in invalid.stderr
server.shutdown()
print("Transport and artifact checks passed")

with tempfile.TemporaryDirectory() as tmp:
    root = pathlib.Path(tmp)
    cfg = root / "scale.json"
    servers = {
        f"svc{i:02d}": {
            "command": sys.executable,
            "args": [
                str(pathlib.Path("benchmarks/fixture.py").resolve()),
                f"svc{i:02d}",
                "--catalogue",
            ],
        }
        for i in range(24)
    }
    cfg.write_text(json.dumps({"mcpServers": servers}))
    calls = [
        {"id": 1, "method": "initialize", "params": {}},
        {"method": "notifications/initialized"},
        {"id": 2, "method": "tools/list"},
        {
            "id": 3,
            "method": "tools/call",
            "params": {
                "name": "search_mcp_tool",
                "arguments": {"service": "svc23", "keywords": ["trace_modules"]},
            },
        },
    ]
    raw = "".join(json.dumps(dict(jsonrpc="2.0", **call)) + "\n" for call in calls)
    out = subprocess.check_output([exe, "--config", str(cfg)], input=raw, text=True)
    replies = [json.loads(line)["result"] for line in out.splitlines()]
    assert len(replies[1]["tools"]) == 3
    assert "(of 24)" in replies[1]["tools"][0]["description"]
    assert (
        json.loads(replies[2]["content"][0]["text"])["hits"][0]["target"]
        == "svc23__trace_modules"
    )
    assert (
        sum(
            len(file.read_text().splitlines())
            for file in (root / "tools_index").glob("*.jsonl")
        )
        == 2400
    )
    assert not (root / "call_log.jsonl").exists()
print("24 services, 2400 indexed tools, three visible tools")
