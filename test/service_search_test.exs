defmodule McpGrepex.ServiceSearchTest do
  use ExUnit.Case, async: true

  @tools %{
    "packages" => [%{"name" => "compare_releases"}, %{"name" => "list_releases"}],
    "releases" => [%{"name" => "compare_packages", "description" => "show differences"}]
  }

  test "scope applies before full matches and partial ranking" do
    terms = ~w(packages releases differences show)

    assert {:matches, [%{target: "releases__compare_packages"}]} =
             McpGrepex.discover(@tools, terms)

    assert {:partial,
            [%{target: "packages__compare_releases"}, %{target: "packages__list_releases"}]} =
             McpGrepex.discover(@tools, terms, service: "packages")

    assert {:matches, [%{target: "packages__compare_releases"}]} =
             McpGrepex.discover(@tools, ~w(compare releases), service: "packages")
  end

  test "fragment fallback and broad samples stay within the named service" do
    assert {:partial, [%{target: "packages__compare_releases"}]} =
             McpGrepex.discover(@tools, ["compareOther"], service: "packages")

    assert {:over_threshold, [%{target: "packages__compare_releases"}]} =
             McpGrepex.discover(@tools, ["releases"], service: "packages", threshold: 1)

    assert {:signpost, []} = McpGrepex.discover(@tools, ["differences"], service: "packages")
    assert {:unknown_service, []} = McpGrepex.discover(@tools, ["compare"], service: "Packages")
  end
end
