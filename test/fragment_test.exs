defmodule McpGrepex.FragmentTest do
  use ExUnit.Case, async: true

  defp catalogue do
    servers =
      ~w(repo docs issues builds logs metrics storage search alerts events jobs packages releases tests tickets calendar contacts mail tasks billing inventory orders reports audit)

    Map.new(servers, fn server ->
      tools =
        for action <- ~w(find list read count check trace explain compare export validate),
            item <-
              ~w(modules commits functions releases packages schemas tests routes jobs events) do
          name = "#{action}_#{item}"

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
    end)
  end

  for {revision, fixture, reference} <- [
        {"879bed5", "b12_queries.json", false},
        {"dcc7f24", "fragment_queries.json", true}
      ] do
    test "13 recorded searches match Peng Qian's grep-mcp-tools #{revision} in order" do
      catalogue = catalogue()

      queries =
        Path.join([__DIR__, "fixtures", unquote(fixture)]) |> File.read!() |> JSON.decode!()

      assert length(queries) == 13

      for [terms, targets] <- queries do
        {_, hits} = McpGrepex.discover(catalogue, terms, reference: unquote(reference))
        assert Enum.map(hits, & &1.target) == targets, inspect(terms)
      end
    end
  end

  test "partial keywords precede fragments and consume the same sample limit" do
    tools = %{"svc" => Enum.map(~w(count_events audit_count events), &%{"name" => &1})}

    assert {:partial, hits} =
             McpGrepex.discover(tools, ["audit", "countEvents"], fallback_sample_size: 2)

    assert Enum.map(hits, & &1.target) == ["svc__audit_count", "svc__count_events"]

    assert {:matches, [%{target: "svc__count_events"}]} =
             McpGrepex.discover(tools, ["count_events"])

    assert {:over_threshold, [_]} = McpGrepex.discover(tools, ["events"], threshold: 1)
    assert [] == McpGrepex.search(tools, ["countEvents"])
  end

  test "overlapping Chinese pairs, digit boundaries and short fragments" do
    tools = %{"svc" => [%{"name" => "统计"}, %{"name" => "事件"}, %{"name" => "total"}]}

    assert {:partial, [%{target: "svc__统计"}, %{target: "svc__事件"}]} =
             McpGrepex.discover(tools, ["统计事件"])

    assert {:partial, [%{target: "svc__total"}]} = McpGrepex.discover(tools, ["v2Total"])
    assert {:signpost, []} = McpGrepex.discover(tools, ["t-x"])
  end
end
