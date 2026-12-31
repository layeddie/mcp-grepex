# Standalone proxy

Build with `mix escript.build`. Give the downstream MCP client the absolute
path of the resulting `mcp-grepex` executable and the arguments
`--config /absolute/path/to/config.json`. The downstream transport is stdio.
Use a private, dedicated directory for configuration and generated files.
Only connect services you trust. Grepex provides no approval or sandbox layer.

```json
{
  "mcpServers": {
    "repo": {"command":"python3","args":["benchmarks/fixture.py","repo"],"env":{}},
    "docs": {"type":"http","url":"https://example.org/mcp","headers":{}},
    "legacy": {"type":"sse","url":"https://example.org/sse"}
  },
  "settings": {
    "threshold":30,
    "fallback_sample_size":10,
    "refresh_interval":600,
    "description_max_servers":15,
    "handshake_timeout":10,
    "index_dir":null
  }
}
```

Replace the illustrative remote endpoints. For a local demo use
`./mcp-grepex --config benchmarks/local.json` in the project root.
The command resolves relative arguments from the working directory.
Use exactly one command or URL per service. URLs default to Streamable HTTP.
Headers and child environment values are literal strings. The stdio
launcher retains basic shell and locale variables and adds configured
variables. HTTP redirects are disabled. Legacy SSE endpoints must share
the configured origin. HTTPS uses OTP certificate and hostname verification.

Service names are case-insensitively unique ASCII letters, digits,
underscores or hyphens. Double underscores separate services from tools.
Use the exact configured spelling for the optional service filter.
All settings are optional. Time intervals are seconds. A custom index directory
or log path resolves relative to the configuration file. Invalid configuration
and startup log errors exit with code 2.

## What the model sees

The proxy advertises search, invocation and status. The search description
includes available service names and counts. A service's optional
`description` overrides its upstream instructions. Descriptions are limited
to 500 code points. Never place credentials in descriptions or schemas.

Search returns JSON text with a kind and hits. Each hit includes its target
and tool definition. Partial results include keyword counts and mark
fragment-only hits as loose. Destructive hints are surfaced to the client.
An over-threshold query asks for refinement. Pass `--b12` to use weighted
sampling instead. The native Elixir API retains the B12 default.

Each service publishes its tool definitions as JSONL under `tools_index/`
beside the config and the proxy writes `_status.json`. Writes use temporary
files and rename. Discovery uses the live in-memory snapshot, so files from
a previous run are never authoritative. Disk updates and change notifications
can lag live discovery by a polling interval. A tool timeout does not undo
side effects. The proxy does not automatically retry an invocation.

## Diagnostics

`--call-log` enables `call_log.jsonl`. Supply a filename after the flag to
override it. This is off by default. Logs include startup and session events,
tool arguments, responses, errors, durations, search outcomes and targets.
Invocation response text is capped at 4,000 characters and serialized arguments
at 8,000. Business data may be sensitive. Protect and remove logs accordingly.

## Verification

Run `mix test`, `mix escript.build`, `python3 benchmarks/smoke.py` and
`python3 benchmarks/parity.py`. The last command starts loopback fixtures.
For an independent check use the [pinned checkout](baseline.md) with its
locked virtual environment and run
`python3 benchmarks/reference_smoke.py /path/to/grep-mcp-tools`.
It uses Peng Qian's HR, IT operations and documentation servers.

Grepex follows the [pinned feature set](https://github.com/qtalen/grep-mcp-tools/tree/dcc7f24a8bd0abf3a04f769732fac30caf260cb4).
It preserves its own JSON response format, Elixir API and optional service
filter. The original proxy emits human-readable text. Clients that parse
the original wording must adapt. The standalone interface differs from the
experimental single-service Yoke adapter. Earlier resident token counts
predate service description injection and need fresh measurement.

### Resident input and interoperability checks

On DeepSeek V4.1 Flash via OpenCode Go, the same Yoke prompt and 22 native
tools cost 5,608 input tokens before adding the standalone proxy schemas.
Each service below had 100 synthetic tools. The three schemas came directly
from the built proxy. Measurements include cached input and exclude results.

| Services | Names displayed | Additional input tokens |
|---:|---:|---:|
| 1 | 1 | 211 |
| 4 | 4 | 226 |
| 12 | 12 | 266 |
| 24 | 15 (default cap) | 286 |
| 24 | 24 | 326 |
| 24 | 15 with short descriptions | 451 |

The example descriptions used “Find and inspect {name} records, recent
changes and activity.” Longer descriptions and different tokenizers change
these figures. These are initial prompt costs, not whole-task savings.

For the Python MCP client check, run
`/path/to/grep-mcp-tools/.venv/bin/python benchmarks/sdk_smoke.py "$PWD" /path/to/grep-mcp-tools`
after building the escript. This exercises the pinned SDK, Unicode,
large payloads, unavailable and empty servers, concurrent calls,
reconnection and child shutdown.
