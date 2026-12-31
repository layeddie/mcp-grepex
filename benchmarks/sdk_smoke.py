import asyncio
import json
import os
import sys
import tempfile
from pathlib import Path

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

t, r = map(Path, sys.argv[1:])


async def run(root):
    cfg = root / "test.json"
    demo = r / "tests/e2e/demo_servers"
    cfg.write_text(
        json.dumps(
            {
                "mcpServers": {
                    "gizmos": {
                        "command": sys.executable,
                        "args": [str(demo / "gizmos.py")],
                        "env": {"SAMPLE": "literal", "B03_PID_FILE": str(root / "pid")},
                    },
                    "fs": {
                        "command": sys.executable,
                        "args": [str(t / "benchmarks/fixture.py"), "fs", "--paginate"],
                    },
                    "dead": {"command": "no-such-mcp-binary-123"},
                    "empty": {
                        "command": sys.executable,
                        "args": [str(demo / "empty.py")],
                    },
                },
                "settings": {"handshake_timeout": 4},
            }
        )
    )
    async with stdio_client(
        StdioServerParameters(
            command=str(t / "mcp-grepex"), args=["--config", str(cfg)]
        )
    ) as (rd, wr):
        async with ClientSession(rd, wr) as s:
            await s.initialize()
            assert len((await s.list_tools()).tools) == 3

            async def call(n, **args):
                res = await s.call_tool(n, args)
                return res.content[0].text

            async def invoke(target, **params):
                return await call("invoke_this_tool", target=target, params=params)

            status = json.loads(await call("check_mcp_status"))
            print(status, flush=True)
            assert (
                status["dead"]["status"] == "offline"
                and status["empty"]["tools"] == 0
                and status["fs"]["tools"] == 2
            )
            assert not (root / "tools_index/empty.jsonl").exists()
            assert len(await call("search_mcp_tool", keywords=["huge_schema"])) > 50000
            assert "中文" in await call("search_mcp_tool", keywords=["中文"])
            assert "收到：北京" == await invoke("gizmos__chinese_echo", text="北京")
            assert "literal" == await invoke("gizmos__echo_env", key="SAMPLE")
            assert "unknown_target" in await invoke("fs__missing")
            slow = asyncio.create_task(invoke("gizmos__slow", seconds=1))
            await asyncio.sleep(0.1)
            assert (
                await invoke("fs__echo", message="ok") == "fs: ok" and not slow.done()
            )
            await slow
            assert len(await invoke("fs__echo", message="z" * 100000)) > 100000
            await invoke("fs__echo", message="disconnect")
            for _ in range(30):
                await asyncio.sleep(0.1)
                if (
                    json.loads(await call("check_mcp_status"))["fs"]["status"]
                    == "ready"
                ):
                    break
            assert await invoke("fs__echo", message="back") == "fs: back"
            print(
                "SDK, unicode, large schemas and replies, fail-soft, concurrency, reconnect passed"
            )
    pid = int((root / "pid").read_text())
    for _ in range(30):
        try:
            os.kill(pid, 0)
        except ProcessLookupError:
            print("Child exited")
            return
        await asyncio.sleep(0.1)
    raise AssertionError("child remains")


with tempfile.TemporaryDirectory() as tmp:
    asyncio.run(asyncio.wait_for(run(Path(tmp)), 30))
