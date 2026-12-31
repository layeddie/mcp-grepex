defmodule McpGrepexTest do
  use ExUnit.Case, async: true
  doctest McpGrepex

  @tool %{
    "name" => "find",
    "inputSchema" => %{"properties" => %{"query" => %{"description" => "Straße"}}}
  }
  @catalogue %{"docs" => [@tool], "code" => [%{"name" => "find"}, %{"name" => "fetch"}]}

  test "matches nested schema text and preserves the complete definition" do
    assert McpGrepex.search(@catalogue, [" docs ", "STRASSE", "query"]) == [
             %{target: "docs__find", tool: @tool}
           ]
  end

  test "orders servers and retains tool order" do
    assert Enum.map(McpGrepex.search(@catalogue, ["f"]), & &1.target) == [
             "code__find",
             "code__fetch",
             "docs__find"
           ]
  end

  test "never returns the whole catalogue for blank input" do
    assert McpGrepex.search(@catalogue, [" "]) == []
    assert McpGrepex.search(@catalogue, []) == []
  end

  test "requires all terms in one entry" do
    assert McpGrepex.search(@catalogue, ["docs", "fetch"]) == []
  end

  test "discovery prefers exact identifiers and preserves the order of other hits" do
    tools = %{
      "repo" => [
        %{"name" => "find_paths", "description" => "See find_callers"},
        %{"name" => "find_callers"},
        %{"name" => "find_callers_recursive"}
      ]
    }

    for terms <- [["FIND_CALLERS"], ["find", "callers"]] do
      assert {:matches, hits} = McpGrepex.discover(tools, terms)

      assert Enum.map(hits, & &1.target) ==
               ~w(repo__find_callers repo__find_paths repo__find_callers_recursive)
    end

    assert {:over_threshold, [_]} = McpGrepex.discover(tools, ["find_callers"], threshold: 1)
    assert hd(McpGrepex.search(tools, ["find_callers"])).target == "repo__find_paths"
  end
end
