"""Exercise the built escript through stdin/stdout from the project root."""
import json
import signal
import subprocess
import time

signal.alarm(20)
with subprocess.Popen(["./mcp-grepex", "--config", "benchmarks/local.json"],
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as proxy:
    def rpc(method, params, ident=1):
        msg = {"jsonrpc": "2.0", "method": method, "params": params}
        if ident is not None:
            msg["id"] = ident
        print(json.dumps(msg), file=proxy.stdin, flush=True)
        if ident is not None:
            response = json.loads(proxy.stdout.readline())
            while response.get("method") == "notifications/tools/list_changed":
                response = json.loads(proxy.stdout.readline())
            assert response["id"] == ident and "result" in response, response
            return response["result"]

    def call(name, **args):
        return rpc("tools/call", {"name": name, "arguments": args})

    def read(name, **args):
        return json.loads(call(name, **args)["content"][0]["text"])

    def ready():
        for _ in range(100):
            status = read("check_mcp_status")
            if all(status[key]["tools"] == 2 for key in ("alpha", "beta")):
                return
            time.sleep(0.03)
        raise AssertionError(status)

    rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                       "clientInfo": {"name": "smoke", "version": "1"}})
    rpc("notifications/initialized", {}, None)
    assert [t["name"] for t in rpc("tools/list", {})["tools"]] == [
        "search_mcp_tool", "invoke_this_tool", "check_mcp_status"]
    ready()
    assert read("check_mcp_status", _session_id="test", _session_cwd="/fixture") == read("check_mcp_status")
    hits = read("search_mcp_tool", keywords=["echo"])["hits"]
    assert [hit["target"] for hit in hits] == ["alpha__echo", "beta__echo"]
    assert call("invoke_this_tool", target=hits[1]["target"], params={"message": "disconnect"})["isError"]
    assert len(read("search_mcp_tool", keywords=["echo"])["hits"]) == 1
    reply = call("invoke_this_tool", target=hits[0]["target"], params={"message": "hello"})
    assert reply["content"][0]["text"] == "alpha: hello"
    ready()
    proxy.stdin.close()
    assert proxy.wait(timeout=5) == 0
    print("stdio smoke passed")
