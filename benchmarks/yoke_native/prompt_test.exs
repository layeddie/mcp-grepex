alias GrepexTrial, as: Trial

messages = [
  %{"role" => "system", "content" => "Prefer structured tools. Preserve old_content."},
  %{"role" => "user", "content" => "=== Prompt & Execution Rules ===\nUse mcp_ragex_grep."},
  %{"role" => "tool", "content" => "original evidence"}
]

tools = [%{name: "mcp_ragex_graph_stats", description: "Statistics", parameters: %{}}]

call = %{
  id: "1",
  name: "invoke_ragex",
  arguments: %{"target" => "ragex__graph_stats", "params" => %{}}
}

%{id: "1", name: "mcp_ragex_graph_stats", arguments: %{}} = Trial.resolve(call, tools)
^call = Trial.resolve(call, [])
bad = %{call | arguments: %{"target" => "ragex__missing", "params" => %{}}}
^bad = Trial.resolve(bad, tools)
available = tools ++ Trial.tools()
{^messages, ^tools} = Trial.prepare(messages, tools)
{^messages, []} = Trial.prepare(messages, [])
{^messages, visible} = Trial.prepare(messages, available)
true = visible == Trial.tools()
other = %{call | id: "2"}

[%{id: "1", name: "mcp_ragex_graph_stats"}, ^bad, %{id: "2", name: "mcp_ragex_graph_stats"}] =
  Trial.resolve_batch([call, bad, other], available)

[^call] = Trial.resolve_batch([call], Trial.tools())
[^call] = Trial.resolve_batch([call], tools)

defs =
  for name <- ~w(grep view find_callers query_graph git_pr_info),
      do: %{"name" => name, "description" => "preview grep", "inputSchema" => %{}}

{:partial, hits} = Trial.discover(defs, ~w(find_callers symbol_references grep view))
["ragex__find_callers", "ragex__grep", "ragex__view" | _] = Enum.map(hits, & &1.target)
true = hits == Enum.uniq_by(hits, & &1.target)
{:matches, [a, b]} = Trial.discover(defs, [" view ", "grep", "view"])
{"ragex__view", "ragex__grep"} = {a.target, b.target}
{:partial, related} = Trial.discover(defs, ~w(symbol_references symbol_definition grep view))
~w(ragex__find_callers ragex__grep ragex__view) = Enum.map(related, & &1.target)
real = %{"name" => "symbol_references", "description" => "References", "inputSchema" => %{}}

{:matches, [%{target: "ragex__symbol_references"}]} =
  Trial.discover([real | defs], ["symbol_references"])

{:signpost, []} = Trial.discover([], ["symbol_references"])
IO.puts("PASS: unchanged prompt, concrete dispatch and multiple exact names")
