# Local transport decision

[Hermes Client](https://hermes-mcp.hexdocs.pm/Hermes.Client.html) documents
supervised clients, stdio and tool operations. [Anubis Client](https://anubis-mcp.hexdocs.pm/building-a-client.html)
also documents negotiation and explicit pagination cursors. Anubis is the
first candidate to revisit for HTTP. This was a documentation comparison.
Neither SDK was benchmarked or tested for disconnects during a call.

For the local pilot use OTP ports and JSON, with one supervised process per
trusted executable. This keeps the library dependency-free and lets the
fixture tests exercise deadlines, JSON-RPC errors and restart behaviour directly.
The trade-off is maintaining a limited subset of the
[MCP lifecycle](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle)
and [tools protocol](https://modelcontextprotocol.io/specification/2025-11-25/server/tools).
Only newline-delimited JSON, version 2025-11-25 and tool operations are in scope.

## Yoke 0.31.1 compatibility

The downstream server also accepts Yoke-Elixir's 2024-11-05 handshake.
That client lists tools immediately after initialize. Only this client/version
pair skips the wait for notifications/initialized. Upstream connections still
use 2025-11-25.

From the project root inside Nix, run the following with a trusted Yoke escript.

```sh
mix escript.build
elixir benchmarks/yoke.exs ~/.yoke/releases/v0.31.1/yoke-darwin-arm64
```

The probe loads the release's JSON and MCP client modules in memory. It
checks enumeration, server health, discovery and echo through the executable.
It does not start Yoke's REPL, model provider, plugin loader or Ragex.

For interactive testing, launch Yoke from the same directory and use
`/mcp add grepex ./mcp-grepex --config benchmarks/local.json` then
`/mcp list`. Expect three new tools. This adds a separate proxy and leaves
built-in tools untouched.
