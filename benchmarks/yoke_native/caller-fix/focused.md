# Four focused tasks with direct Ragex and Grepex

DeepSeek V4.1 Flash answered all four [questions](focused-tasks.json) correctly in both setups. We scored factual answers, allowing extra explanation and formatting. The [three broader tasks](README.md#three-broader-tasks) had mixed results.

| Question | Verified answer in both runs | After searching Grepex |
| --- | --- | --- |
| Who calls `register_plugins/1`? | `initialize_ragex_tools` and `start_and_register_mcp_server` | Called `find_callers` and checked source |
| Who calls `unregister_plugins/1` and where? | `Yoke.MCP.ServerManager.handle_call/3`, line 300 | Read source and called `find_callers` |
| Where is `unregister_plugins/1` defined? | `lib/yoke/plugin/loader.ex:39` | Read source |
| How many nodes are in the graph? | 3,310 (3,123 functions and 187 modules) | Called `graph_stats` |

The two registration calls are at lines 622 and 1170 of `lib/yoke/mcp/server_manager.ex` in Yoke v0.40.0. The question asked only for function names. The node count came from both live indexes.

With direct access, DeepSeek used the Ragex grep alias on the first three tasks. A symbol lookup also failed on the second task. Only the fourth task produced a successful graph query with direct access.

## How we ran it

Each question ran once per setup through OpenCode Go with a fresh index of the same 183 Elixir files, the original Yoke prompt, native permission checks and read-only tools. Both setups used the same [Ragex fixes](ragex-0.50.1-callers.patch). We alternated which setup went first and allowed five requests per task. No question named either tool suite. The [adapter](../adapter.ex) mentions `find_callers` and the last question explicitly asks about the graph.

| Across four tasks | Direct Ragex | Grepex |
| --- | ---: | ---: |
| Tools exposed per request | 134 | 25 |
| Provider requests | 11 | 13 |
| Total tokens including cached input | 341,252 | 89,260 |
| Cached input tokens | 241,920 | 71,168 |

Grepex reduced initial input by 22,128 tokens in every pair. Full-session totals also reflect different source reads, replies and request counts. These four runs per setup cannot establish how reliably the model will discover tools on other tasks.
