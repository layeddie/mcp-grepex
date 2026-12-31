defmodule McpGrepex.Session do
  @moduledoc false
  alias McpGrepex.{Stdio, Index}

  def open(cfg, log) do
    File.mkdir_p!(cfg.dir)

    reserved = [
      cfg.path,
      Path.join(cfg.dir, "_status.json")
      | Enum.map(Map.keys(cfg.servers), &Path.join(cfg.dir, &1 <> ".jsonl"))
    ]

    if length(Enum.uniq(reserved)) != length(reserved) or log in reserved,
      do: raise(ArgumentError, "Config, log and index paths must differ")

    if log do
      File.mkdir_p!(Path.dirname(log))

      if File.exists?(log) and not File.regular?(log),
        do: raise(ArgumentError, "Invalid call log")

      case File.write(log, "", [:append]) do
        :ok -> IO.puts(:stderr, "call log enabled: #{log}")
        _ -> raise ArgumentError, "call log error: #{log}"
      end

      File.chmod!(log, 0o600)
    end

    {:ok, pool} = Stdio.start_link(cfg.servers, cfg.settings)
    deadline = System.monotonic_time(:millisecond) + cfg.settings["handshake_timeout"] * 1000
    wait(pool, deadline)
    ctx = Map.merge(cfg, %{pool: pool, log: log})
    status = sync(ctx, nil)

    IO.puts(
      :stderr,
      "#{Enum.count(status, fn {_, v} -> v.status == :ready end)}/#{map_size(status)} upstreams connected"
    )

    record(ctx, %{
      kind: "startup",
      version: "0.1.0",
      pid: System.pid(),
      config_path: cfg.path,
      settings: cfg.settings,
      servers: health(status)
    })

    owner = self()
    watcher = spawn_link(fn -> watch(ctx, status, owner) end)
    Map.put(ctx, :watcher, watcher)
  end

  defp wait(pool, deadline) do
    if System.monotonic_time(:millisecond) < deadline and
         Enum.any?(Stdio.status(pool), fn {_, s} -> s.status == :connecting end) do
      Process.sleep(25)
      wait(pool, deadline)
    end
  end

  defp watch(ctx, state, owner) do
    receive do
      :listen ->
        Process.put(:listen, true)
        watch(ctx, state, owner)

      {:stop, from} ->
        send(from, :stopped)
    after
      250 ->
        if Process.alive?(owner) do
          next = sync(ctx, state)

          if next != state and Process.get(:listen, false),
            do:
              IO.puts(JSON.encode!(%{jsonrpc: "2.0", method: "notifications/tools/list_changed"}))

          watch(ctx, next, owner)
        end
    end
  end

  def close(ctx) do
    send(ctx.watcher, {:stop, self()})

    receive do
      :stopped -> :ok
    after
      1000 -> :ok
    end

    Supervisor.stop(ctx.pool)
  end

  defp health(state), do: Map.new(state, fn {k, v} -> {k, Map.drop(v, [:definitions])} end)

  defp sync(ctx, prev) do
    current =
      Map.new(Stdio.snapshots(ctx.pool), fn {name, _, {status, tools}} ->
        old = if prev, do: prev[name]

        if old && old.status == status && old.definitions == tools do
          {name, old}
        else
          Index.save(ctx.dir, name, tools)
          ready = status == :ready

          {name,
           %{
             status: status,
             state: if(ready, do: "live", else: "dead"),
             reason: if(ready, do: nil, else: to_string(status)),
             updated_at: DateTime.utc_now(),
             tools: length(tools),
             definitions: tools
           }}
        end
      end)

    if current != prev or not File.exists?(Path.join(ctx.dir, "_status.json")),
      do: Index.status(ctx.dir, health(current))

    current
  end

  def services(ctx) do
    live =
      Stdio.status(ctx.pool) |> Enum.filter(fn {_, v} -> v.status == :ready end) |> Enum.sort()

    limit = ctx.settings["description_max_servers"]

    instructions = Stdio.instructions(ctx.pool)

    names =
      for {name, v} <- Enum.take(live, limit) do
        desc =
          case String.trim(ctx.servers[name]["description"] || "") do
            "" -> Map.get(instructions, name, "")
            value -> value
          end

        chars = desc |> String.split() |> Enum.join(" ") |> String.codepoints()

        desc =
          cond do
            chars == [] -> nil
            length(chars) > 500 -> Enum.join(Enum.take(chars, 497)) <> "..."
            true -> Enum.join(chars)
          end

        "#{name} (#{v.tools} tools)" <> if(desc, do: ": " <> desc, else: "")
      end

    suffix = if length(live) > limit, do: " (of #{length(live)})", else: ""
    unavailable = map_size(ctx.servers) - length(live)

    label =
      if names == [],
        do: "No services connected",
        else: "Services: " <> Enum.join(names, ", ") <> suffix

    if unavailable > 0,
      do: label <> " (#{unavailable} unavailable, use check_mcp_status)",
      else: label
  end

  def record(%{log: nil}, _), do: :ok

  def record(ctx, event) do
    data =
      JSON.encode!(
        Map.merge(event, %{
          ts: DateTime.utc_now(),
          seq: System.unique_integer([:positive, :monotonic])
        })
      )

    if File.write(ctx.log, [data, "\n"], [:append]) != :ok,
      do: IO.puts(:stderr, "Cannot append call log")
  end

  def log_call(%{log: nil}, _, _, _, _), do: :ok

  def log_call(ctx, name, args, response, start) do
    text =
      case response do
        %{result: %{content: [%{text: value} | _]}} ->
          value

        %{result: %{"content" => parts}} when is_list(parts) ->
          Enum.map_join(parts, "\n", fn
            %{"text" => value} when is_binary(value) -> value
            part -> JSON.encode!(part)
          end)

        _ ->
          JSON.encode!(response)
      end

    info =
      if name == "search_mcp_tool" do
        case JSON.decode(text) do
          {:ok, %{"hits" => hits, "kind" => kind}} ->
            %{
              targets: Enum.map(hits, & &1["target"]),
              outcome: %{branch: kind, hits: length(hits)}
            }

          _ ->
            %{}
        end
      else
        %{}
      end

    raw = JSON.encode!(args)

    failed =
      Map.has_key?(response, :error) or get_in(response, [:result, :isError]) == true or
        get_in(response, [:result, "isError"]) == true

    record(
      ctx,
      Map.merge(info, %{
        kind: "call",
        args_chars: String.length(raw),
        tool: name,
        args: if(String.length(raw) > 8000, do: String.slice(raw, 0, 8000), else: args),
        duration_ms: System.monotonic_time(:millisecond) - start,
        is_error: failed,
        error_kind:
          cond do
            not failed -> nil
            String.contains?(text, "unknown_target") -> "invalid_target"
            true -> "upstream_error"
          end,
        response_chars: String.length(text),
        response: if(name == "invoke_this_tool", do: String.slice(text, 0, 4000), else: text)
      })
    )
  end
end
