defmodule McpGrepex.Config do
  @moduledoc false
  @defaults %{
    "threshold" => 30,
    "fallback_sample_size" => 10,
    "refresh_interval" => 600,
    "description_max_servers" => 15,
    "handshake_timeout" => 10,
    "index_dir" => nil
  }
  def load(path) do
    path = Path.expand(path)

    with {:ok, data} <- File.read(path),
         {:ok, %{"mcpServers" => servers} = cfg} when is_map(servers) <- JSON.decode(data) do
      settings = Map.get(cfg, "settings", %{})
      ensure(is_map(settings), "settings")

      for {k, v} <- settings do
        ensure(
          Map.has_key?(@defaults, k) and
            if(k == "index_dir", do: is_nil(v) or is_binary(v), else: is_integer(v) and v > 0),
          "settings.#{k}"
        )
      end

      opts = Map.merge(@defaults, settings)

      Enum.reduce(servers, MapSet.new(), fn {name, s}, seen ->
        key = String.downcase(name)

        ensure(
          Regex.match?(~r/\A[A-Za-z0-9_-]+\z/, name) and not String.contains?(name, "__") and
            not MapSet.member?(seen, key) and is_map(s),
          name
        )

        validate(name, s)
        MapSet.put(seen, key)
      end)

      %{
        path: path,
        servers: servers,
        settings: opts,
        dir: Path.expand(opts["index_dir"] || "tools_index", Path.dirname(path))
      }
    else
      _ -> raise ArgumentError, "Invalid config or mcpServers in #{path}"
    end
  end

  defp validate(n, s) do
    ensure(Map.has_key?(s, "command") != Map.has_key?(s, "url"), n)

    if Map.has_key?(s, "command") do
      ensure(
        Map.get(s, "type", "stdio") == "stdio" and is_binary(s["command"]) and s["command"] != "",
        n
      )
    else
      ensure(Map.get(s, "type", "http") in ["http", "sse"] and is_binary(s["url"]), n)
      uri = URI.parse(s["url"])

      ensure(
        uri.scheme in ["http", "https"] and uri.host not in [nil, ""] and is_nil(uri.userinfo),
        n
      )
    end

    args = Map.get(s, "args", [])
    ensure(is_list(args) and Enum.all?(args, &is_binary/1), n <> ".args")
    desc = Map.get(s, "description", "")
    ensure(is_binary(desc) or is_nil(desc), n <> ".description")

    for field <- ["env", "headers"] do
      pairs = Map.get(s, field, %{})

      ensure(
        is_map(pairs) and
          Enum.all?(pairs, fn {k, v} ->
            is_binary(v) and k != "" and not String.contains?(k, ["=", "\r", "\n", <<0>>]) and
              not String.contains?(
                v,
                if(field == "headers", do: ["\r", "\n", <<0>>], else: [<<0>>])
              )
          end),
        n <> "." <> field
      )
    end
  end

  defp ensure(false, field), do: raise(ArgumentError, "Invalid configuration: " <> field)
  defp ensure(true, _), do: :ok
end
