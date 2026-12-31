[path] = System.argv()

tools =
  for %{"function" => f} <- JSON.decode!(File.read!(path))["tools"],
      do: %{name: f["name"], description: f["description"], parameters: f["parameters"]}

defs = GrepexTrial.discovery_definitions(tools)

for terms <- [
      [
        "call graph",
        "callers",
        "callees",
        "symbol references",
        "metaast search",
        "symbol definition",
        "dependencies"
      ],
      ["find_callers", "find_callees", "symbol_references", "degree centrality", "pagerank"]
    ] do
  {_, hits} = GrepexTrial.discover(defs, terms)
  targets = Enum.map(hits, & &1.target)
  IO.inspect(Enum.take(targets, 4))
  true = "ragex__query_graph" in targets
  true = "ragex__find_callers" in targets
end

for tool <- tools,
    "mcp_ragex_" <> name <- [tool.name],
    query <- [[name], String.split(name, "_")] do
  target = "ragex__" <> name
  {:matches, [%{target: ^target} | _]} = GrepexTrial.discover(defs, query)
end

[unchanged] =
  GrepexTrial.discovery_definitions([
    %{name: "mcp_ragex_query_graph", description: "Graph", parameters: %{}}
  ])

"Graph" = unchanged["description"]
IO.puts("PASS: mixed graph searches, exact and split names, absent get_calls")
