# Deferred Ragex discovery in Yoke 0.31.1

**Question for maintainers** — Would an opt-in way to defer Ragex tool definitions be useful if all tools remain registered and Yoke still checks each concrete operation?

This experiment follows [Yoke issue 17](https://github.com/Oeditus/yoke/issues/17). The earlier suggestion concerned disabling or selecting tools at startup. This prototype keeps Ragex running. It changes which definitions the interactive session sends to the provider.

## Result on a real read-only tool

Yoke returned identical graph statistics in both configurations. When the workspace explicitly denied `mcp_ragex_graph_stats`, both configurations returned identical denial text. SHA-256 hashes and per-request counts are in [the recorded results](../benchmarks/results/yoke-native.json).

| Measurement | Original | Deferred | Reduction |
|---|---:|---:|---:|
| Tools in each request | 123 | 24 | 99 fewer |
| Opening request, bytes | 96,861 | 18,967 | 80.4% |
| Opening request, estimated tokens | 21,445 | 4,265 | 80.1% |
| Allowed task, total request bytes | 194,107 | 58,730 | 69.7% |
| Allowed task, cumulative estimated input | 43,025 | 13,274 | 69.1% |
| Denied task, cumulative estimated input | 42,963 | 13,212 | 69.2% |

The deferred path required **three provider requests instead of two**. It sent less data overall. An extra model turn could still increase latency. Request bytes are measured. Token counts are local o200k_base estimates over raw JSON bodies. Cumulative input includes repeated history. Provider tokenisation, caching and billing will differ.

## What actually ran

The test drives Yoke's interactive REPL over a pseudo-terminal in four disposable workspaces. A scripted HTTP responder on loopback asks for graph statistics. It uses a fake key and returns predetermined tool calls. The Yoke session, plugin loader, permission checks and Ragex graph operation run locally. No model inference is involved.

1. The original arm uses the packaged Yoke modules and calls `mcp_ragex_graph_stats` directly.
2. The trial arm loads two recompiled Yoke modules plus the small Elixir adapter and catalogue. The provider sees 21 ordinary tools and `search_ragex`, `invoke_ragex` and `ragex_status`. The responder requests a search for `graph_stats`, checks the returned target and requests its invocation.
3. The adapter resolves the target against the tools available for that turn. The original tool name and arguments go through Yoke's plan and permission checks. The generic invocation callback cannot execute operations directly.
4. Both arms run again with a workspace denial for the original operation. The harness checks the named denial and compares the hashes of the complete tool results across each pair.
5. The harness checks all 102 captured Ragex definitions. Each identifier ranks first when queried verbatim and when split at underscores. This measures known-name retrieval. A model choosing keywords from a task is a separate test.

## Reproduce in an isolated directory

Use the [v0.31.1 release](https://github.com/Oeditus/yoke/releases/tag/v0.31.1) and [matching source](https://github.com/Oeditus/yoke/tree/9021391). Supply the trusted release escript itself and the directory containing Yoke's mix.exs. The launcher in a user's PATH may be a shell wrapper. The kit includes neither a Yoke executable nor a source checkout.

Requirements are Bash, patch, Python 3, uv, Elixir 1.20.5 and Erlang/OTP 29.1.2. The included Nix shell supplies Elixir, Erlang and Python. Run from the unpacked kit root with uv and patch on PATH. The first setup can download Python 3.14 and tiktoken 0.12.0. With those cached set UV_OFFLINE=1 for offline execution.

```sh
bash benchmarks/yoke_native/run.sh /path/to/yoke-darwin-arm64 /path/to/yoke-source > observed.json
python3 -m json.tool observed.json
```

The script exits nonzero on a failed assertion. Progress goes to stderr. Expect four sessions, 123 versus 24 tools, 204 successful ranking checks and matching output hashes within each pair. Exact sizes can vary across environments. The runner checks source hashes, applies [the patch](../benchmarks/yoke_native/yoke.patch) only to temporary copies, and uses the release's bundled dependencies for both arms. The temporary build is removed on exit. Review [the adapter](../benchmarks/yoke_native/adapter.ex) and [the scripted provider](../benchmarks/yoke_native/trial.py) before running.

## Scope and open questions

- One read-only action in a small empty workspace with a known target. No evidence yet for real model tool selection, coding quality, write operations, multi-tool plans or startup and embedding costs.
- The trial changes interactive request construction. Existing system instructions still mention individual Ragex tools. Real model trials should check stale tool names and repeated searches.
- Search reads the registered catalogue. Invocation resolves against the current turn's available tools. Before production use, align visibility across both paths, validate plugin lifecycle changes, and test review mode, aliases, confirmation policies, malformed targets and cancellation.
- The proposed next test is a small DeepSeek comparison with identical coding tasks, including no-tool tasks and ambiguous searches. Record success rate, invalid calls, total input and elapsed time before deciding on a default.

Tested 14 December 2026 on Apple M2 Max, 64 GB, macOS 26.7.1 (25G241), arm64. Yoke 0.31.1, Ragex 0.46.1, Elixir 1.20.5, OTP 29.1.2. Tested release SHA-256 `a567042fcc64e21746746b732d3060519ea870d84cf1626223a63b25f16775d3`. The supplied patch is specific to this version. See [Yoke's licence](../benchmarks/yoke_native/YOKE-LICENSE).

Inspiration came from [Peng Qian's grep-mcp-tools](https://github.com/qtalen/grep-mcp-tools), [my-useful-skills](https://github.com/qtalen/my-useful-skills) and [OpenAI MCPFS](https://github.com/openai/mcpfs).
