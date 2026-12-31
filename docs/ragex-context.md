# Yoke and Ragex catalogue replay, 14 December 2026

**Recommendation** — test native discovery with an exact-name preference in an
isolated Yoke prototype. Keep the existing permission check for each underlying
tool. A generic invocation permission must never authorise all Ragex actions.

The [follow-up native trial](yoke-native.md) implements the ranking preference. This page and its saved results describe the earlier ranking. The current replay will report improved first-result counts.

## Opening request

| Configuration | Tools | Tool definition tokens | Request bytes | Request tokens |
|---|---:|---:|---:|---:|
| Captured Yoke | 123 | 19,710 | 96,865 | 21,450 |
| Captured Yoke plus external proxy | 126 | 19,885 | 97,644 | 21,625 |
| Simulated native replacement | 24 | 2,562 | 19,080 | 4,302 |

The simulated replacement saves 17,148 estimated tokens (79.9% of the
request, 87.0% of tool definitions). The external proxy alone still exposes
all 102 Ragex definitions. This explains why the [earlier external tool
comparison](yoke-context.md) saw much smaller savings.

Two independent pairs of isolated Yoke REPL sessions produced identical
[replay metrics](../benchmarks/results/ragex.json). A loopback responder
captured the first request for “Find callers of Example.run/1 in this project.”
The second session registered the actual proxy to obtain its three
provider-visible schemas. The replay verifies equality of all original tool
definitions, keeps the direct request's prompt, settings and other 21 tools,
and replaces exactly the 102 mcp_ragex_ definitions with those three schemas.
The actual client sent the first two configurations only.

## Discovery and routing

The native Elixir catalogue accepted all 102 schemas. Every target routed to
the expected name through a test callback. No Ragex action ran. Search
retained the provider-visible descriptions and parameter schemas.

| Input | Intended tool present | First result | Only result |
|---|---:|---:|---:|
| Exact name | 102/102 | 84/102 | 69/102 |
| Name split on underscores | 102/102 | 62/102 | 41/102 |
| Ten hand-picked keyword probes | 9/10 | 8/10 | 1/10 |

The first two rows assume knowledge of the tool names. In an offline ranking
experiment, putting an exact identifier first after joining keywords with
underscores raised both first-result counts to 102/102. This is an upper
bound for known names. The library remains unchanged. The query “callers”
returned find_callers fifth of five (997 estimated tokens), while “transitive
callers” missed the intended find_paths. A model still needs to choose
relevant keywords and interpret the results.

## Cumulative replay input

| Calls | Direct | Search once for find_callers | Search once for callers |
|---:|---:|---:|---:|
| 1 | 42,981 | 13,856 | 15,272 |
| 2 | 64,593 | 18,771 | 20,895 |
| 5 | 129,915 | 34,068 | 38,316 |

These are scripted estimates summed over successive request bodies. The
replay appends real discovery results, scripted tool requests varying arity
and identical synthetic one-line file references. It assumes successful
selection, one search, target reuse and resending the full history. Only
the first call answers the original prompt. Longer paths are sensitivity
tests. Actual approvals, model behaviour, inference latency, provider token
accounting, caching and billing remain untested.

## Reproduce

Apple M2 Max, macOS 26.7.1, Yoke 0.31.1 with Ragex 0.46.1 (same escript
SHA-256 as the earlier report), Elixir 1.20.5 / OTP 29.1.2. Counts use
o200k_base on UTF-8 JSON. Run from the project root with cached dependencies.
Use a private temporary directory because captures include session prompts.
Only the aggregate replay metrics belong in version control.

```sh
nix develop -c mix escript.build
export PATH="$HOME/.asdf/installs/elixir/1.20.5-otp-29/bin:$HOME/.asdf/installs/erlang/29.1.2/bin:$PATH"
work=$(mktemp -d /private/tmp/grepex.XXXXXX)
uv run --offline --no-project --with tiktoken==0.12.0 --python 3.14 python benchmarks/context.py \
  ~/.yoke/releases/v0.31.1/yoke-darwin-arm64 --capture-ragex "$work"
uv run --offline --no-project --with tiktoken==0.12.0 --python 3.14 python benchmarks/ragex.py "$work" > "$work/report.json"
diff -u benchmarks/results/ragex.json "$work/report.json"
```
