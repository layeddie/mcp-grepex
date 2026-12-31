# Verify the entire provider-visible catalogue without calling the tools.
alias McpGrepex.Catalogue
[path] = System.argv()
%{"tools" => tools} = path |> File.read!() |> JSON.decode!()

definitions =
  for %{"function" => %{"name" => "mcp_ragex_" <> name} = f} <- tools do
    %{"name" => name, "description" => f["description"], "inputSchema" => f["parameters"]}
  end

count = length(definitions)
true = count in [102, 111, 112]
{:ok, catalogue} = Catalogue.new(%{"ragex" => definitions})

for %{"name" => name} <- definitions do
  target = "ragex__" <> name

  for query <- [[name], String.split(name, "_")] do
    {:matches, [%{target: ^target} | _]} = Catalogue.discover(catalogue, query)
  end
end

IO.puts("PASS: #{count} exact and #{count} split names ranked first")
