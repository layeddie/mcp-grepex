"""Disposable newline-delimited MCP server. No network or personal data."""
import json
import signal
import sys
import time

signal.signal(signal.SIGPIPE, signal.SIG_DFL)
server = sys.argv[1]
extra = False
names = ["echo", "repeat"]
if "--catalogue" in sys.argv:
    names = [f"{action}_{item}" for action in
             "find list read count check trace explain compare export validate".split()
             for item in "modules commits functions releases packages schemas tests routes jobs events".split()]
for line in sys.stdin:
    request = json.loads(line)
    if "id" not in request:
        continue
    method = request["method"]
    params = request.get("params", {})
    if method == "initialize":
        result = {"protocolVersion": params["protocolVersion"], "capabilities": {"tools": {}},
                  "serverInfo": {"name": server, "version": "1"}}
    elif method == "tools/list":
        result = {"tools": [
            {"name": name, "description": f"{server} fixture {name}",
             "inputSchema": {"type": "object", "required": ["message"],
                             "properties": {"message": {"type": "string", "description": "postal code"}}}}
            for name in names + (["extra"] if extra else [])]}
        if "--paginate" in sys.argv:
            if params.get("cursor") == "second":
                result["tools"] = result["tools"][1:]
            else:
                result["tools"] = result["tools"][:1]
                result["nextCursor"] = "second"
    elif method == "tools/call":
        if params["arguments"].get("message") == "refresh":
            extra = True
            print(json.dumps({"jsonrpc": "2.0", "method": "notifications/tools/list_changed"}), flush=True)
        if params["arguments"].get("message") == "slow":
            time.sleep(0.4)
        if params["arguments"].get("message") == "rpc_error":
            print(json.dumps({"jsonrpc": "2.0", "id": request["id"],
                              "error": {"code": -32602, "message": "invalid", "data": 42}}), flush=True)
            continue
        if params["arguments"].get("message") == "disconnect":
            sys.exit(0)
        label = server
        if "--catalogue" in sys.argv:
            assert params["name"] in names
            label = params["name"]
        value = params["arguments"].get("message")
        valid = isinstance(value, str)
        result = {"isError": not valid, "content": [{"type": "text", "text":
                  f"{label}: {value}" if valid else "message must be a string"}]}
    else:
        print(json.dumps({"jsonrpc": "2.0", "id": request["id"],
                          "error": {"code": -32601, "message": "unknown method"}}), flush=True)
        continue
    print(json.dumps({"jsonrpc": "2.0", "id": request["id"], "result": result}), flush=True)
