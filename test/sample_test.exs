defmodule McpGrepex.SampleTest do
  use ExUnit.Case, async: true

  test "over-threshold sample favours name, title, description, then schema" do
    tools = [
      %{"name" => "schema", "inputSchema" => %{"description" => "needle"}},
      %{"name" => "description", "description" => "needle"},
      %{"name" => "title", "title" => "needle"},
      %{"name" => "needle"},
      %{"name" => "other", "description" => "needle"}
    ]

    assert {:over_threshold, hits} =
             McpGrepex.discover(%{"svc" => tools}, ["needle"], threshold: 4)

    assert Enum.map(hits, & &1.target) == ~w(svc__needle svc__title svc__description svc__other)
  end

  test "reserve coverage before rotating through fresh families" do
    tools = Enum.map(~w(read_file_a read_file_b read_doc_c write_doc), &%{"name" => &1})

    assert {:partial, hits} =
             McpGrepex.discover(%{"svc" => tools}, ["read", "write"], fallback_sample_size: 3)

    assert Enum.map(hits, & &1.target) == ~w(svc__read_file_a svc__write_doc svc__read_doc_c)
  end
end
