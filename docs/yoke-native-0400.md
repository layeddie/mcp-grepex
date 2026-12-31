# Deferred Ragex discovery in Yoke 0.40.0

This opt-in trial builds an overlay in a disposable directory. The installed
Yoke launchers and standalone Grepex server are unchanged.

The adapter passes all messages through unchanged. Discovery instructions
live in the search_ragex tool description. When discovery
and invocation are both available, the provider sees 22 other tools plus
search_ragex, invoke_ragex and ragex_status. The 112 deferred definitions
include four Yoke aliases. All remain registered.

When a query lists registered tool names, Grepex returns their schemas in
request order. If the catalogue lacks symbol_references or symbol_definition,
discovery can suggest find_callers or grep respectively. These are partial
matches. Direct callers cover only a subset of references, and text search
requires source verification. Only registered targets can be invoked.
Ordinary keyword queries retain the combined search and threshold.

Before the plan gate, the adapter resolves each invocation against the
effective tool list for that turn. Yoke checks concrete permissions, dispatches
the permitted batch and restores result order. Invalid targets cannot execute
through the wrapper. The search catalogue reflects registered tools, so a
temporarily unavailable target can still appear in search results.

## Offline checks

Use Elixir 1.20.5 and OTP 29.1.2 with a matching stock escript and v0.40.0
checkout. From the Grepex root, set YOKE_ESCRIPT and YOKE_SOURCE and run

```sh
export PYTHONDONTWRITEBYTECODE=1
work=$(mktemp -d /tmp/grepex.XXXXXXXX)
here=benchmarks/yoke_native
python3 "$here/build.py" "$YOKE_ESCRIPT" "$YOKE_SOURCE" "$work/build"
python3 "$here/trial.py" "$work/build" --bytes-only
python3 "$here/concurrency.py" "$work/build"
```

The terminal harness needs the runtime binaries on PATH even with an empty
HOME. It uses a loopback mock provider with a dummy key. The recorded run
also restricted outbound networking to loopback and Unix sockets on macOS.

The [scripted results](../benchmarks/results/yoke-native-0400.json) show
identical allowed and denied graph_stats output hashes. First-request size
fell from 105,723 to 21,223 bytes. Discovery required an extra round trip.
No tokenizer or hosted model was used. These byte counts do not establish
model quality, token usage or cost.

The mixed batch test traces two graph_stats handler intervals in different
BEAM processes, with a denied mcp_ragex_view between them. It checks for
overlap, concrete denial and ordered result IDs. This checks concurrent
dispatch for this workload. Individual tools can still serialize internally.

## DeepSeek V4.1 Flash on Yoke's Elixir source

On 29 December 2026, the trial used OpenCode Go, temperature zero, and
the 183 Elixir files under lib from Yoke v0.40.0 (ccbdfa9). Each run used
a disposable workspace. Initial system and user messages matched exactly.
The question asked for direct callers of Yoke.Plugin.Loader.register_plugins/1,
their arities, call sites and what each registers. It named no tools.

Source inspection found two calls in lib/yoke/mcp/server_manager.ex.
The alias at line 17 refers to Yoke.Plugin.Loader. initialize_ragex_tools/2
registers generated Ragex wrappers at line 622. start_and_register_mcp_server/4
registers external MCP wrappers at line 1170.

The previous experimental adapter invoked find_callers, which reported zero
callers. DeepSeek recovered both from source. The intermediate exact-name
build returned unrelated partial matches for missing names. Replaying its
first tool request with the final adapter placed find_callers first and
removed those unrelated results. DeepSeek still chose source tools.

A fresh final run also ranked find_callers first, but DeepSeek used source
tools without invoking it. After six requests the harness stopped. Replaying
those six responses locally and allowing two further live requests produced
both correct caller names, arities and lines. The answer contained a stray
library/ path in the heading despite the correct lib/ paths in the entries.
The final run plus continuation used 100,837 provider tokens including cached
input. The previous adapter used 68,113. The four trials together used
302,164, excluding locally replayed responses. These single-task observations
do not establish improved invocation rates or cost savings.
