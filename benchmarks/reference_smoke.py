"""Run against a checkout of qtalen/grep-mcp-tools dcc7f24 with uv sync --locked."""

import json
import pathlib
import signal
import socket
import subprocess
import sys
import tempfile
import time

signal.alarm(40)
source = pathlib.Path(sys.argv[1]).resolve()
python = str(source / ".venv/bin/python")
demos = source / "tests/e2e/demo_servers"
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
with socket.socket() as sock:
    sock.bind(("127.0.0.1", 0))
    docs_port = sock.getsockname()[1]
docs = subprocess.Popen(
    [python, str(demos / "docs.py"), "--port", str(docs_port)],
    stdout=subprocess.DEVNULL,
)
http = subprocess.Popen(
    [python, str(demos / "itops.py"), "--port", str(port)], stdout=subprocess.DEVNULL
)
try:
    for _ in range(100):
        try:
            socket.create_connection(("127.0.0.1", port), timeout=0.2).close()
            break
        except OSError:
            time.sleep(0.1)
    with tempfile.TemporaryDirectory() as tmp:
        cfg = pathlib.Path(tmp) / "config.json"
        cfg.write_text(
            json.dumps(
                {
                    "mcpServers": {
                        "hr": {"command": python, "args": [str(demos / "hr.py")]},
                        "docs": {
                            "type": "sse",
                            "url": f"http://127.0.0.1:{docs_port}/sse",
                        },
                        "itops": {"url": f"http://127.0.0.1:{port}/mcp"},
                    }
                }
            )
        )
        with subprocess.Popen(
            ["./mcp-grepex", "--config", str(cfg)],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
        ) as p:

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
                    file=p.stdin,
                    flush=True,
                )
                if ident:
                    for line in p.stdout:
                        r = json.loads(line)
                        if r.get("id") == ident:
                            return r["result"]
                    raise RuntimeError("unexpected EOF")

            rpc("initialize", {"protocolVersion": "2025-11-25"})
            rpc("notifications/initialized", {}, None)
            tools = rpc("tools/list", {})["tools"]
            print(tools[0]["description"])
            assert "Employee records" in tools[0]["description"]
            result = rpc(
                "tools/call",
                {
                    "name": "invoke_this_tool",
                    "arguments": {"target": "docs__list_documents", "params": {}},
                },
            )
            assert "12 documents" in result["content"][0]["text"], result
            for name in ["hr", "itops"]:
                result = rpc(
                    "tools/call",
                    {
                        "name": "invoke_this_tool",
                        "arguments": {
                            "target": name + "__search",
                            "params": {"query": "test"},
                        },
                    },
                )
                print(result["content"][0]["text"])
                assert not result.get("isError")
            result = rpc(
                "tools/call",
                {
                    "name": "invoke_this_tool",
                    "arguments": {"target": "itops__firehose", "params": {}},
                },
            )
            assert len(result["content"][0]["text"]) >= 100000
            p.stdin.close()
            assert p.wait(timeout=5) == 0
finally:
    docs.terminate()
    docs.wait(timeout=5)
    http.terminate()
    http.wait(timeout=5)
