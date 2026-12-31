"""Compare real Yoke request bodies with a simulated native catalogue swap."""
import hashlib
import json
import subprocess
import sys
from pathlib import Path

import tiktoken

enc = tiktoken.get_encoding("o200k_base")
folder = Path(sys.argv[1])
raw = (folder / "direct.json").read_text()
direct = json.loads(raw)
proxy = json.loads((folder / "proxy.json").read_text())


def compact(obj):
    return json.dumps(obj, separators=(",", ":"), ensure_ascii=False)


def size(text):
    return {"bytes": len(text.encode()), "tokens": len(enc.encode_ordinary(text))}


def name(t):
    return t["function"]["name"]


prefix = "mcp_ragex_"
base = [t for t in direct["tools"] if not name(t).startswith(prefix)]
ragex = [t for t in direct["tools"] if name(t).startswith(prefix)]
wrapper = [t for t in proxy["tools"] if name(t).startswith("mcp_bench_")]
assert sorted([t for t in proxy["tools"] if t not in wrapper], key=name) == sorted(direct["tools"], key=name)
assert {name(t) for t in wrapper} == {"mcp_bench_" + n for n in
                                      ["search_mcp_tool", "invoke_this_tool", "check_mcp_status"]}
assert len(ragex) == 102 and len(base) == 21
assert compact(direct) == raw
deferred = dict(direct, tools=base + wrapper)
tools = [{"name": name(t)[len(prefix):], "description": t["function"]["description"],
          "inputSchema": t["function"]["parameters"]} for t in ragex]
names = [t["name"] for t in tools]
probes = {"find_callers": ["callers"], "find_dead_code": ["unused", "code"],
          "find_duplicates": ["duplicate", "code"], "git_blame": ["author", "line"],
          "find_circular_dependencies": ["circular", "dependencies"],
          "analyze_impact": ["blast", "radius"], "find_paths": ["transitive", "callers"],
          "graph_stats": ["graph", "statistics"], "git_history": ["commit", "history"],
          "semantic_search": ["semantic", "search"]}
queries = [[n] for n in names] + [n.split("_") for n in names] + list(probes.values())
run = subprocess.run(["elixir", "-r", "lib/mcp_grepex.ex", "-r", "lib/mcp_grepex/catalogue.ex",
                      "benchmarks/ragex.exs"], input=compact(dict(tools=tools, queries=queries)),
                     text=True, stdout=subprocess.PIPE, check=True)
lines = run.stdout.splitlines()
assert len(lines) == len(queries)


def inspect_query(query, expected):
    line = results[tuple(query)]
    data = json.loads(line)
    targets = [h["target"] for h in data["hits"]]
    target = "ragex__" + expected
    # Offline alternative only. Keep every hit but prioritise the complete identifier.
    preferred = "ragex__" + "_".join(query)
    promoted = sorted(targets, key=lambda t: t != preferred)
    return dict(query=query, expected=expected, kind=data["kind"], hits=len(targets),
                promoted_rank=promoted.index(target)+1 if target in promoted else None,
                rank=targets.index(target)+1 if target in targets else None, **size(line))


results = dict(zip(map(tuple, queries), lines))
report = {"schema_sha256": hashlib.sha256(compact(sorted(ragex, key=name)).encode()).hexdigest()}
for key, body in [("direct", direct), ("deferred", deferred)]:
    report[key] = dict(count=len(body["tools"]), catalogue=size(compact(body["tools"])),
                       request=size(compact(body)))
for mode, terms in [("exact", [[n] for n in names]), ("split", [n.split("_") for n in names])]:
    rows = [inspect_query(q, n) for q, n in zip(terms, names)]
    report[mode] = dict(found=sum(bool(r["rank"]) for r in rows),
                        first=sum(r["rank"] == 1 for r in rows),
                        promoted_first=sum(r["promoted_rank"] == 1 for r in rows),
                        unique=sum(r["hits"] == r["rank"] == 1 for r in rows),
                        ambiguous_or_missing=[r for r in rows if r["hits"] != 1 or not r["rank"]])
report["exact_find_callers"] = inspect_query(["find_callers"], "find_callers")
report["probes"] = [inspect_query(q, n) for n, q in probes.items()]


def task(use_proxy, count, query):
    body = dict(deferred if use_proxy else direct, messages=list(direct["messages"]))
    steps = [size(compact(body))]

    def exchange(tool, args, output):
        ident = f"call_{len(steps)}"
        call = dict(id=ident, type="function", function=dict(name=tool, arguments=compact(args)))
        body["messages"].extend([dict(role="assistant", content=None, tool_calls=[call]),
                                 dict(role="tool", tool_call_id=ident, content=output)])
        steps.append(size(compact(body)))

    if use_proxy:
        assert inspect_query(query, "find_callers")["rank"]
        exchange("mcp_bench_search_mcp_tool", {"keywords": query}, results[tuple(query)])
    for i in range(count):
        params = dict(module="Example", function_name="run", arity=i+1)
        output = compact([{"file": "lib/example.ex", "line": i+20}])
        if use_proxy:
            exchange("mcp_bench_invoke_this_tool", dict(target="ragex__find_callers", params=params), output)
        else:
            exchange("mcp_ragex_find_callers", params, output)
    return {k: sum(step[k] for step in steps) for k in ("bytes", "tokens")}


report["replay"] = {n: {"direct": task(False, n, []),
                        "exact": task(True, n, ["find_callers"]),
                        "callers": task(True, n, ["callers"])} for n in (1, 2, 5)}
print(json.dumps(report, indent=2))
