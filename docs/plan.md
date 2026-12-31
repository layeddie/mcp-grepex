# Implementation plan

Keep the project usable independently of Navigator. The first useful release
lets an agent find and call a tool on a local stdio server using three MCP tools.

## 0. Establish the baseline — complete

Pin a revision of [the Python implementation](https://github.com/qtalen/grep-mcp-tools)
and record its licence, runtime and exact launch commands. Use two disposable
stdio fixtures with overlapping tool names, nested schemas and a harmless echo
operation. Keep credentials and personal MCP settings out of fixtures.

Capture expected targets, ordering, descriptions and errors for exact matches,
partial matches, blank input, no matches, excessive matches, malformed arguments
and one disconnected server. Replay identical queries against Elixir. Record
intentional differences. See the [measured baseline](baseline.md) for scope and reproduction.

## 1. Deliver a local end-to-end path — local pilot verified

The native catalogue validates names, bounds discovery and dispatches through
a host callback. The [stdio implementation](transport.md) passed local
fixture and executable tests. No external agent or Yoke integration was run.
Before wider use validate against independent servers, add cancellation and
address sequential downstream processing.

- Evaluate Elixir MCP libraries against handshake, pagination, timeouts and
  structured errors. Record the choice before adding a dependency.
- Keep search pure. Add fallback ranking and bounded output from baseline cases.
  Validate server identifiers and target uniqueness before publishing a snapshot.
- Supervise one connection per upstream. Serialize calls per server and bound
  waits. Refresh snapshots atomically, exclude unavailable tools and recover
  with backoff. Never automatically replay a failed mutation.
- Expose search_mcp_tool, invoke_this_tool and check_mcp_status. Verify an agent
  can discover and call echo while the second server fails and recovers.

## 2. Expand compatibility

Add Streamable HTTP and contract tests. Keep secrets and tool payloads out of
logs. Test stale targets, protocol errors and cancellation. Add a thin CLI
for servers, search, describe, call and status using the same core. Defer FUSE,
embeddings and a dashboard until measurements justify them.

## 3. Measure practical value

Compare direct MCP (including native deferred discovery where available),
Python, Elixir MCP and CLI on identical coding tasks. Fix the model, tool set
and repository revision. Repeat runs and report task success, wrong calls,
initial and total tokens, latency and recovery. Include tasks requiring no tool.
Adopt only where quality holds and measured costs or reliability improve.

### Yoke reference integration

[External 100-tool comparison](yoke-context.md) completed on 14 December 2026.
[Native Ragex catalogue replay](ragex-context.md) completed offline. The [native Yoke trial](yoke-native.md) exercised a real allowed and denied Ragex operation. Live model selection remains open.

Revisit [issue 17](https://github.com/Oeditus/yoke/issues/17) with all tools
still available. Record Yoke and Ragex revisions, OS and hardware. Capture
requests with a local fake provider. Compare full definitions against
native catalogue discovery using identical synthetic tools and prompts.
Measure request bytes separately from model-specific token counts. Verify
equivalent permissions, execution and failure behaviour. Measure startup
and embedding overhead separately. An external proxy alone cannot replace
Yoke’s in-process Ragex definitions. No upstream changes or paid inference
are needed for this first comparison.

## 4. Optional Navigator V2 integration

Pilot read-only research in one stage. Navigator owns workflow and approvals.
Filter discovery and independently authorise each invocation against the
current stage. Record target, outcome and duration. Test denial after a stage
change and document bypasses through other agent access paths. Keep Navigator
usable with the proxy disabled.

The 15 December [0.36.1 native experiment](yoke-native-0361.md) includes discovery-aware instructions and passed local execution and denial checks. A fresh paired DeepSeek task remains the next live experiment.

Submitted the 0.36.1 experimental proposal as https://github.com/Oeditus/yoke/issues/27. Public kit at https://gist.github.com/layeddie/3bdfdeef538f079a8d202e97b65f62d0 . Installed native overlay at ~/.yoke/releases/v0.36.1-grepex. Use yoke for deferred discovery and yoke-original for the unmodified baseline.
