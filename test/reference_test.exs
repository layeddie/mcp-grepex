defmodule McpGrepex.ReferenceTest do
  use ExUnit.Case, async: true

  @external_resource "test/fixtures/reference.json"
  @cases File.read!("test/fixtures/reference.json") |> JSON.decode!()

  defp catalogue do
    for server <- ["beta", "alpha"], into: %{} do
      tools =
        for name <- ["echo", "repeat"] do
          %{
            "name" => name,
            "description" => "#{server} fixture #{name}",
            "inputSchema" => %{
              "type" => "object",
              "required" => ["message"],
              "properties" => %{
                "message" => %{"type" => "string", "description" => "postal code"}
              }
            }
          }
        end

      {server, tools}
    end
  end

  for {%{"name" => "search_mcp_tool"} = sample, index} <- Enum.with_index(@cases) do
    test "Python snapshot #{index} #{inspect(sample["args"])}" do
      sample = unquote(Macro.escape(sample))
      {kind, hits} = McpGrepex.discover(catalogue(), sample["args"]["keywords"], threshold: 2)
      assert Atom.to_string(kind) == sample["kind"]
      # B12 now returns a bounded sample where v0.1.0 returned no hits.
      if kind == :over_threshold do
        assert Enum.map(hits, & &1.target) == ~w(alpha__echo alpha__repeat)
      else
        assert Enum.map(hits, &[&1.target, &1.tool["description"]]) == sample["hits"]
      end
    end
  end

  test "a refreshed snapshot excludes the disconnected server" do
    assert {:matches, [%{target: "alpha__echo"}]} =
             McpGrepex.discover(Map.delete(catalogue(), "beta"), ["echo"])
  end

  test "partial results are bounded and duplicate terms do not change rank" do
    assert {:partial, [%{target: "alpha__echo"}, %{target: "beta__echo"}]} =
             McpGrepex.discover(catalogue(), ["echo", "ECHO", "alpha", "missing"],
               fallback_sample_size: 2
             )
  end
end
