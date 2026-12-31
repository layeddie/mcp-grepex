# Phase 0 reference run

On 13 December 2026, two consecutive local runs of Peng Qian’s
[grep-mcp-tools 0.1.0](https://github.com/qtalen/grep-mcp-tools/tree/dcc7f24a8bd0abf3a04f769732fac30caf260cb4)
([MIT](https://github.com/qtalen/grep-mcp-tools/blob/dcc7f24a8bd0abf3a04f769732fac30caf260cb4/LICENSE))
produced identical [normalised observations](../test/fixtures/reference.json).
Python 3.14.3, mcp 2.3.0, Elixir 1.20.5, OTP 29.1.2, Apple Silicon macOS.
The reference runs as a separate program. No provider, agent configuration
or personal MCP servers are used.

## Reproduce from the repository root

Requires Git and uv. The initial download needs network access.

```sh
work=$(mktemp -d)
git clone https://github.com/qtalen/grep-mcp-tools.git "$work/ref"
git -C "$work/ref" checkout --detach dcc7f24a8bd0abf3a04f769732fac30caf260cb4
(cd "$work/ref" && uv sync --locked --no-dev --python 3.14.3)
"$work/ref/.venv/bin/python" benchmarks/reference.py > "$work/actual.json"
diff -u test/fixtures/reference.json "$work/actual.json"
nix develop -c mix test
```

The probe starts the proxy with a temporary configuration and two disposable
stdio servers in reverse alphabetical order. Each offers echo and repeat.
It retains ordered target/description pairs, outcome categories and invocation
errors. It omits transport IDs and presentation details. ExUnit uses the
checked-in sample offline.

## Observations

| Probe | Observed Python behaviour |
| --- | --- |
| echo | alpha then beta, including both descriptions |
| ALPHA + postal + echo | Only alpha’s echo, matching nested parameter text |
| echo + absent | Two partial hits |
| alpha + echo + absent | Three partial hits, best score first, then server and tool order |
| Blank / absent | Usage guidance / service list, both with no hits |
| fixture | Four matches above threshold two, no tools listed |
| Valid call / missing message | Echoed text / tool error |
| Disconnect beta, then call alpha | Connection error followed by successful alpha echo |
| Immediate echo search | Both entries still listed before refresh |

## Boundaries

Elixir replays eight searches against a static snapshot. Four calls run
against a native fixture callback, mapping the transport error to `:closed`.
The host explicitly replaces the snapshot to exclude beta. Automatic detection,
reconnection and live Elixir wire compatibility remain untested. The original baseline used whole keywords only. No token savings, latency
improvement or model selection accuracy can be inferred from this run.

## Fragment matching

`McpGrepex.discover/3` now adapts Peng Qian’s [fragment fallback](https://github.com/qtalen/grep-mcp-tools/blob/dcc7f24a8bd0abf3a04f769732fac30caf260cb4/src/grep_mcp_tools/search.py#L197-L223)
([MIT notice](grep-mcp-tools-LICENSE.txt)). When no tool matches every
keyword, whole-keyword hits come first. Fragments fill unused places in
the sample. For example, `audit__count_events` contributes `audit`, `count`
and `events`. The strict `search/2` API still requires whole keywords.

Run `mix test test/fragment_test.exs` to compare ordered targets with
13 searches recorded against the reference on 24 fixture servers.
The test compares targets only. The two proxies format responses differently.

## B12 search sampling

The selector follows [Peng Qian’s development snapshot](https://github.com/qtalen/grep-mcp-tools/blob/879bed59fe3f5f0b472f8d3b8213ea1aadda334a/src/grep_mcp_tools/search.py#L272-L427).
When partial matches exceed the sample size, it reserves space for keywords
and rotates through them, favouring different tool families within each
server. A term scores once, using the strongest matching field (name 4,
title 3, description 2, other 1). Equal scores retain server and source order.

An over-threshold search now returns a sample with the existing
`:over_threshold` tag. Treat those hits as incomplete. The sample is capped
by both the threshold and the fallback sample size. The historical release
snapshot above predates this behaviour. The 13-query test uses
`b12_queries.json` from the development snapshot. The earlier
`fragment_queries.json` records the release results for comparison.
