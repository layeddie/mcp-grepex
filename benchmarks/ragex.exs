# Replay provider-visible schemas through the real library. No Ragex tool is executed.
alias McpGrepex.Catalogue
%{"tools" => tools, "queries" => queries} = IO.read(:stdio, :eof) |> JSON.decode!()
{:ok, catalogue} = Catalogue.new(%{"ragex" => tools})

for %{"name" => name} <- tools do
  target = "ragex__" <> name

  {:ok, ^name} =
    Catalogue.invoke(catalogue, target, %{}, fn "ragex", tool, %{} -> {:ok, tool} end)
end

for terms <- queries do
  {kind, hits} = Catalogue.discover(catalogue, terms)
  IO.puts(JSON.encode!(%{kind: kind, hits: hits}))
end
