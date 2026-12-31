# Yoke 0.36.1 native discovery experiment

Tested 15 December 2026 using Yoke 0.36.1, bundled Ragex 0.49.0,
Elixir 1.20.5 and Erlang/OTP 29.1.2 on Apple M2 Max (64 GB),
macOS 26.7.1 arm64.

## Result

| Measurement | Original | Deferred |
| --- | ---: | ---: |
| Provider-visible tools | 133 | 25 |
| Initial request bytes | 104,195 | 22,318 |
| Initial estimated input tokens | 23,365 | 5,096 |
| Allowed task cumulative input tokens | 46,865 | 15,767 |
| Denied task cumulative input tokens | 46,803 | 15,705 |
| Provider requests per task | 2 | 3 |

The initial token estimate fell 78.2%. Cumulative input fell 66.4% for
the allowed graph-statistics task. The deferred arm adds explicit discovery
guidance to the existing system and rules-bearing user messages. Its prompt
therefore differs deliberately from the original. This comparison measures
the combined prompt and catalogue change.

All 111 Ragex-prefixed definitions remain registered, including aliases.
They are replaced in provider requests by three discovery tools. Every exact
identifier and underscore-split identifier ranked first in a native catalogue
check. Known-name retrieval does not establish natural-language selection
accuracy.

The allowed task executed the real graph_stats operation. Original and
deferred results matched by SHA-256. An explicit workspace denial for
mcp_ragex_graph_stats produced the same denial in both arms.
The adapter resolves concrete tool names before existing plan, permission
and execution paths. Prompt assertions cover system and user guidance,
editing-rule preservation and unavailable targets.

## Reproduce

From this repository root, with Elixir 1.20.5, OTP 29.1.2, Python,
Bash, patch and uv on PATH, run the following using a trusted release
escript and matching source checkout.

```sh
bash benchmarks/yoke_native/run.sh /path/to/yoke-0.36.1 /path/to/yoke-source > observed.json
```

The runner extracts bundled dependencies and compiles modified source copies
in a temporary directory. It starts four isolated REPL sessions against a
scripted loopback provider and checks the actual results. It requires no
provider key. The first uv run may download Python and tokenizer dependencies.
Set UV_OFFLINE=1 after caching them for offline runs.
The source hashes in build.py enforce the supported source versions.
The executable checksum tested was
dd24c95d1b2e68e6403c44f79c894ec1982d3b788b4b4917ff1aed76e40b276c.

## Limits and next evaluation

This is a real execution test driven by predetermined tool calls. There is
no model inference. o200k_base counts are local estimates over request JSON,
with no provider chat template, billing or caching accounting. No claim is
made about inference latency, real coding quality or dollar savings.

Next run one paired read-only EdgeBatcher task with DeepSeek V4.1 Flash.
Freeze the project files and start fresh sessions for both arms on this
release. Score factual findings, unexpected shell use, repeated discovery,
failed calls, complete provider usage and elapsed time. The existing long
EdgeBatcher conversation includes implementation and compression, so it
cannot be used as the original arm of that pair.

The wider investigation remains open for review mode, plugin lifecycle,
aliases, confirmations and multi-tool plans. The historical 0.31.1 kit and
results retain their own version labels.

## Inspiration and attribution

- [OpenAI MCPFS](https://github.com/openai/mcpfs), introduced to us through [the Coding Nexus article about MCPFS](https://medium.com/coding-nexus/openai-just-open-sourced-mcpfs-turn-mcp-servers-into-filesystems-your-ai-agents-can-use-3f647823ca3a), inspired the planned shell interface. Technical behaviour was checked against the official repository.
- [Peng Qian's my-useful-skills and Product Design Bible](https://github.com/qtalen/my-useful-skills) informed the experiment's documentation, explicit assumptions and evidence-led iteration.
- [Peng Qian's grep-mcp-tools](https://github.com/qtalen/grep-mcp-tools) supplied the direct inspiration for searching tool definitions and exposing search, invocation and status through three tools.
