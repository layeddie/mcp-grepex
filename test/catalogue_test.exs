defmodule McpGrepex.CatalogueTest do
  use ExUnit.Case, async: true
  alias McpGrepex.Catalogue
  @external_resource "test/fixtures/reference.json"
  @cases File.read!("test/fixtures/reference.json") |> JSON.decode!()
  @tools [%{"name" => "echo"}]

  test "route the captured calls to an in-process fixture and drop disconnected targets" do
    {:ok, initial} = Catalogue.new(%{"beta" => @tools, "alpha" => @tools})
    calls = Enum.filter(@cases, &(&1["name"] == "invoke_this_tool"))
    assert length(calls) == 4

    final =
      Enum.reduce(calls, initial, fn sample, snapshot ->
        args = sample["args"]
        result = Catalogue.invoke(snapshot, args["target"], args["params"], &echo/3)
        assert elem(result, 0) == :error == sample["error"]

        case result do
          {:error, :closed} ->
            assert sample["text"] =~ "Connection closed"
            {:ok, updated} = Catalogue.new(%{"alpha" => @tools})
            updated

          {_, text} ->
            assert text == sample["text"]
            snapshot
        end
      end)

    assert {:matches, [%{target: "alpha__echo"}]} = Catalogue.discover(final, ["echo"])

    assert {:error, :unknown_target} =
             Catalogue.invoke(final, "beta__echo", %{}, fn _, _, _ -> flunk() end)
  end

  test "reject invalid or ambiguous names" do
    assert {:error, :invalid_server} = Catalogue.new(%{"a__b" => @tools})
    assert {:error, :invalid_tool} = Catalogue.new(%{"a" => [%{}]})
    assert {:error, :duplicate_target} = Catalogue.new(%{"a" => @tools ++ @tools})
  end

  defp echo("beta", "echo", %{"message" => "disconnect"}), do: {:error, :closed}
  defp echo(server, "echo", %{"message" => msg}), do: {:ok, "#{server}: #{msg}"}
  defp echo(_, "echo", %{}), do: {:error, "message must be a string"}
end
