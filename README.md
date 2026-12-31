# mcp-grepex

An experimental standalone Elixir MCP proxy for trusted local stdio servers.
Instead of sending every upstream tool definition on every request, it exposes
three operations. Search by keyword, invoke a selected target, or check server health.

Grepex keeps tool definitions in memory and searches their JSON text.
[Peng Qian’s original proxy](https://github.com/qtalen/grep-mcp-tools/tree/dcc7f24a8bd0abf3a04f769732fac30caf260cb4)
writes a plain-text JSONL index. Grepex returns the service list on demand.
Its standalone interface measured 204 additional input tokens on DeepSeek
V4.1 Flash with 24 synthetic servers and 2,400 tools (5,812 with the proxy
versus 5,608 without). This excludes search results and service listings.
Different models and hosts may count tokens differently.

The [Yoke experiment and Ragex fixes](benchmarks/yoke_native/caller-fix/README.md)
use a separate single-service adapter. Yoke is optional.

The native Elixir library searches in-memory tool definitions and routes known
targets through a caller-supplied function. The host owns permissions, schema
validation and snapshot updates. The supervised stdio client and proxy support local MCP tool servers.

## Yoke experiment

The [native comparison and reproduction guide](docs/yoke-native.md) covers a temporary Yoke 0.31.1 patch, a scripted local provider and the original tool permission checks.

## Inspiration

- [OpenAI MCPFS](https://github.com/openai/mcpfs) inspired the planned shell interface.
- [qtalen/my-useful-skills](https://github.com/qtalen/my-useful-skills) inspired the project.
- Peng Qian’s [grep-mcp-tools](https://github.com/qtalen/grep-mcp-tools) inspired
  the three-tool design and provides our [behavioural reference](docs/baseline.md).

## Try the live connections

Start a fresh session from the repository root with `nix develop` then `iex -S mix`.
The fixtures are real stdio subprocesses with simulated data.

```elixir
alias McpGrepex.Stdio
{:ok, pool} = Stdio.start_link(%{
  "alpha" => ["python3", "benchmarks/fixture.py", "alpha"],
  "beta" => ["python3", "benchmarks/fixture.py", "beta", "--paginate"]
})
Stdio.status(pool)
Stdio.discover(pool, ["echo"])
Stdio.invoke(pool, "alpha__echo", %{"message" => "hello"})
Stdio.invoke(pool, "beta__echo", %{"message" => "disconnect"})
Stdio.status(pool)
Supervisor.stop(pool)
```

Both servers initialise asynchronously. Wait for `:ready` before searching.
Beta reconnects automatically, so the offline interval may already have passed
when you check status. A successful RPC can still carry `"isError" => true`.

## Run the MCP proxy

Inside the Nix shell run `mix escript.build` then `python3 benchmarks/smoke.py`.
For an MCP client use `./mcp-grepex --config benchmarks/local.json` with this
directory as the working directory. Only use trusted commands and clients.
Commands inherit environment variables and the proxy exposes all configured
tools with no approval layer. Keep credentials out of fixture runs.

When you know the service, pass its exact name to `search_mcp_tool`.

```json
{"service":"packages","keywords":["compare","releases"]}
```

The equivalent Elixir call is `Stdio.discover(pool, ["compare", "releases"], service: "packages")`.
Omit `service` to search all live servers. An unknown or unavailable name
returns `unknown_service` with no hits. Use `check_mcp_status` to check names.
The filter only affects discovery. It grants no permissions and does not
restrict which targets can be invoked.

The proxy exposes `search_mcp_tool`, `invoke_this_tool` and `check_mcp_status`.
It handles downstream requests sequentially. The native client supports parallel
calls across servers and returns `:busy` for overlapping calls on one server.
A timeout closes the connection without replay. It cannot undo side effects or
guarantee termination of an uncooperative external process. See the
[transport decision](docs/transport.md) for limits.

## Try in-memory search

From the project root, run `nix develop` (Elixir 1.20.5, OTP 29.1.2, project-local
Mix home), then `iex -S mix`.

```elixir
tools = %{"repo" => [%{"name" => "find", "description" => "Search commits"}]}
McpGrepex.search(tools, ["repo", "commits"])
```

Expect one result with target `repo__find` and the original definition.
For bounded discovery and dispatch, try this local example in the same session.

```elixir
alias McpGrepex.Catalogue
{:ok, snapshot} = Catalogue.new(tools)
{:matches, [hit]} = Catalogue.discover(snapshot, ["commits"])
Catalogue.invoke(snapshot, hit.target, %{}, fn server, tool, args ->
  {:ok, {server, tool, args}}
end)
```

Only dispatch after checking the intended target. Partial matches are suggestions.

## Verify

```sh
nix develop -c bash -c 'mix format --check-formatted && mix compile --warnings-as-errors && mix test'
```

See the [implementation plan](docs/plan.md) for compatibility and evaluation criteria.

See the [Yoke 0.40.0 offline trial](docs/yoke-native-0400.md) for deferred Ragex discovery, concrete permissions and concurrent execution.
