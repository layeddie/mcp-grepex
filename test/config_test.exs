defmodule McpGrepex.ConfigTest do
  use ExUnit.Case, async: true
  alias McpGrepex.Config
  @moduletag :tmp_dir

  defp load(dir, servers, settings) do
    path = Path.join(dir, "config.json")
    File.write!(path, JSON.encode!(%{mcpServers: servers, settings: settings}))
    Config.load(path)
  end

  test "disambiguates transport and rejects malformed entries before launch", %{tmp_dir: dir} do
    for server <- [
          %{},
          %{url: "file:///tmp"},
          %{command: "a", url: "https://example.org"},
          %{command: "a", type: "sse"},
          %{url: "http://localhost", type: "stdio"},
          %{command: "a", env: %{key: 1}},
          %{command: "a", args: "arg"},
          %{command: "a", description: []}
        ] do
      assert_raise ArgumentError, ~r/bad/, fn -> load(dir, %{bad: server}, %{}) end
    end
  end

  test "server names are unique and unambiguous", %{tmp_dir: dir} do
    for names <- [["a", "A"], ["hr__dev"], ["a.b"], ["a/b"], [""]] do
      assert_raise ArgumentError, fn -> load(dir, Map.new(names, &{&1, %{command: "x"}}), %{}) end
    end
  end

  test "settings reject unknown keys and invalid limits", %{tmp_dir: dir} do
    for setting <- [
          %{threshold: true},
          %{refresh_interval: 0},
          %{thresholds: 2},
          %{index_dir: 4},
          %{handshake_timeout: -1}
        ] do
      assert_raise ArgumentError, fn -> load(dir, %{}, setting) end
    end
  end

  test "paths resolve relative to config and values remain literal", %{tmp_dir: dir} do
    assert load(dir, %{}, %{}).dir == Path.join(dir, "tools_index")

    cfg =
      load(dir, %{svc: %{url: "https://example.org", headers: %{Authorization: "${TOKEN}"}}}, %{
        index_dir: "custom"
      })

    assert cfg.dir == Path.join(dir, "custom")
    assert cfg.servers["svc"]["headers"]["Authorization"] == "${TOKEN}"
  end
end
