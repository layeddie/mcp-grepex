"""Run with the pinned reference virtualenv. Write results only to stdout."""
import json
from pathlib import Path
import re
import signal
import subprocess
import sys
import tempfile

fixture = Path(__file__).with_name("fixture.py").resolve()
signal.alarm(30)
with tempfile.TemporaryDirectory() as directory:
    config = Path(directory) / "config.json"
    servers = {name: {"command": sys.executable, "args": [str(fixture), name]}
               for name in ["beta", "alpha"]}
    config.write_text(json.dumps({"mcpServers": servers, "settings": {"threshold": 2}}))
    with subprocess.Popen([sys.executable, "-m", "grep_mcp_tools", "--config", str(config)],
                          cwd=directory, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                          text=True, env={"PATH": "/usr/bin:/bin", "HOME": directory}) as proc:
        def rpc(method, params, ident=1):
            msg = {"jsonrpc": "2.0", "method": method, "params": params}
            if ident is not None:
                msg["id"] = ident
            print(json.dumps(msg), file=proc.stdin, flush=True)
            if ident is not None:
                for line in proc.stdout:
                    reply = json.loads(line)
                    if reply.get("id") == ident:
                        return reply
                raise RuntimeError("unexpected EOF")

        rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                           "clientInfo": {"name": "probe", "version": "1"}})
        rpc("notifications/initialized", {}, None)
        cases = []
        def call(name, **args):
            reply = rpc("tools/call", {"name": name, "arguments": args})
            result = reply["result"]
            text = result["content"][0]["text"]
            case = {"name": name, "args": args, "error": result["isError"]}
            if name == "search_mcp_tool":
                case["kind"] = next((kind for prefix, kind in [
                    ("Partial match", "partial"), ("Usage:", "empty_keywords"),
                    ("No tools", "signpost"), ("Too many", "over_threshold")]
                    if text.startswith(prefix)), "matches")
                case["hits"] = re.findall(r"^(\w+__\w+) - (.+)$", text, re.M)
                assert case["kind"] != "matches" or case["hits"], text
            else:
                case["text"] = text
            cases.append(case)

        for terms in [["echo"], ["ALPHA", "postal", "echo"], ["echo", "absent"],
                      ["alpha", "echo", "absent"], [" "], ["absent"], ["fixture"]]:
            call("search_mcp_tool", keywords=terms)
        for target, params in [("alpha__echo", {"message": "hello"}), ("alpha__echo", {}),
                               ("beta__echo", {"message": "disconnect"}),
                               ("alpha__echo", {"message": "still here"})]:
            call("invoke_this_tool", target=target, params=params)
        call("search_mcp_tool", keywords=["echo"])
        proc.stdin.close()
        assert proc.wait(timeout=5) == 0
        print(json.dumps(cases, indent=2))
