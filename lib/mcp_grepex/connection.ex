defmodule McpGrepex.Connection do
  @moduledoc false
  use GenServer
  alias McpGrepex.Catalogue
  @version "2025-11-25"
  @limit 4_194_304

  def start_link(config), do: GenServer.start_link(__MODULE__, config)

  @impl true
  def init({name, spec, settings}) do
    Process.flag(:trap_exit, true)
    send(self(), :connect)
    Process.send_after(self(), :refresh, settings["refresh_interval"] * 1000)

    {:ok,
     %{
       name: name,
       instructions: nil,
       command: spec["command"],
       args: Map.get(spec, "args", []),
       env: Map.get(spec, "env", %{}),
       timeout: settings["handshake_timeout"] * 1000,
       interval: settings["refresh_interval"] * 1000,
       port: nil,
       status: :connecting,
       tools: [],
       pending: nil,
       delay: 250,
       pages: [],
       cursors: MapSet.new(),
       refresh: false
     }}
  end

  @impl true
  def handle_call(:instructions, _, s), do: {:reply, s.instructions, s}
  def handle_call(:snapshot, _, s), do: {:reply, {s.status, s.tools}, s}

  def handle_call({:invoke, name, params, timeout}, from, s) do
    cond do
      s.status != :ready ->
        {:reply, {:error, :offline}, s}

      s.pending != nil ->
        {:reply, {:error, :busy}, s}

      not Enum.any?(s.tools, &(&1["name"] == name)) ->
        {:reply, {:error, :unknown_target}, s}

      true ->
        {:noreply, ask(s, "tools/call", %{name: name, arguments: params}, {:call, from}, timeout)}
    end
  end

  @impl true
  def handle_info(:refresh, s) do
    Process.send_after(self(), :refresh, s.interval)

    if s.status == :ready,
      do: {:noreply, receive_message(s, %{"method" => "notifications/tools/list_changed"})},
      else: {:noreply, s}
  end

  def handle_info(:connect, s) do
    with path when is_binary(path) <- System.find_executable(s.command) do
      port =
        Port.open({:spawn_executable, path}, [
          :binary,
          :exit_status,
          {:line, @limit},
          {:env, child_env(s.env)},
          {:args, s.args}
        ])

      params = %{
        protocolVersion: @version,
        capabilities: %{},
        clientInfo: %{name: "mcp-grepex", version: "0.1.0"}
      }

      {:noreply, ask(%{s | port: port}, "initialize", params, :init)}
    else
      _ -> {:noreply, offline(s, :missing_command)}
    end
  rescue
    ErlangError -> {:noreply, offline(s, :spawn_failed)}
    ArgumentError -> {:noreply, offline(s, :spawn_failed)}
  end

  def handle_info({port, {:data, {:eol, line}}}, %{port: port} = s) when is_port(port) do
    case JSON.decode(line) do
      {:ok, %{"jsonrpc" => "2.0"} = message} -> {:noreply, receive_message(s, message)}
      _ -> {:noreply, offline(s, :invalid_jsonrpc)}
    end
  end

  def handle_info({port, {:data, {:noeol, _}}}, %{port: port} = s),
    do: {:noreply, offline(s, :too_large)}

  def handle_info({port, {:exit_status, _}}, %{port: port} = s),
    do: {:noreply, offline(s, :closed)}

  def handle_info({:EXIT, port, _}, %{port: port} = s), do: {:noreply, offline(s, :closed)}

  def handle_info({:timeout, id}, %{pending: {id, _, _}} = s),
    do: {:noreply, offline(s, :timeout)}

  def handle_info(_, s), do: {:noreply, s}

  defp receive_message(s, %{"method" => "notifications/tools/list_changed"}) do
    if s.pending, do: %{s | refresh: true}, else: list(s)
  end

  defp receive_message(s, %{"method" => method, "id" => id}) do
    reply =
      if method == "ping",
        do: %{result: %{}},
        else: %{error: %{code: -32601, message: "Unsupported method"}}

    if write(s, Map.put(reply, :id, id)), do: s, else: offline(s, :closed)
  end

  defp receive_message(%{pending: {id, stage, timer}} = s, %{"id" => id} = response) do
    Process.cancel_timer(timer)
    advance(%{s | pending: nil}, stage, response)
  end

  defp receive_message(s, _), do: s

  defp advance(s, :init, %{
         "result" => %{"protocolVersion" => version, "capabilities" => %{"tools" => tools}} = init
       })
       when is_map(tools) and version in [@version, "2025-06-18", "2025-03-26", "2024-11-05"] do
    s = %{s | instructions: init["instructions"]}
    if write(s, %{method: "notifications/initialized"}), do: list(s), else: offline(s, :closed)
  end

  defp advance(s, :list, %{"result" => %{"tools" => tools} = page}) when is_list(tools) do
    s = %{s | pages: [tools | s.pages]}

    case page["nextCursor"] do
      nil ->
        all = s.pages |> Enum.reverse() |> Enum.concat()

        case Catalogue.new(%{s.name => all}) do
          {:ok, _} ->
            refreshed(%{
              s
              | tools: all,
                status: :ready,
                delay: 250,
                pages: [],
                cursors: MapSet.new()
            })

          _ ->
            offline(s, :invalid_catalogue)
        end

      cursor when is_binary(cursor) ->
        if MapSet.member?(s.cursors, cursor) or MapSet.size(s.cursors) >= 99 do
          offline(s, :invalid_cursor)
        else
          ask(
            %{s | cursors: MapSet.put(s.cursors, cursor)},
            "tools/list",
            %{cursor: cursor},
            :list
          )
        end

      _ ->
        offline(s, :invalid_cursor)
    end
  end

  defp advance(s, {:call, from}, reply) do
    result =
      case reply do
        %{"result" => result} when is_map(result) -> {:ok, result}
        %{"error" => error} -> {:error, {:rpc, error}}
        _ -> {:error, :invalid_response}
      end

    GenServer.reply(from, result)
    refreshed(s)
  end

  defp advance(s, _, _), do: offline(s, :handshake_failed)

  defp refreshed(%{refresh: true} = s), do: list(s)
  defp refreshed(s), do: s
  defp list(s), do: ask(%{s | refresh: false}, "tools/list", %{}, :list)

  defp ask(s, method, params, stage, timeout \\ nil) do
    timeout = timeout || s.timeout
    id = System.unique_integer([:positive, :monotonic])
    timer = Process.send_after(self(), {:timeout, id}, timeout)
    s = %{s | pending: {id, stage, timer}}
    if write(s, %{id: id, method: method, params: params}), do: s, else: offline(s, :closed)
  end

  defp child_env(env) do
    keep =
      ~w(HOME LOGNAME PATH SHELL TERM USER LANG LC_ALL TMPDIR SYSTEMROOT USERPROFILE APPDATA LOCALAPPDATA TEMP)

    removed =
      for k <- Map.keys(System.get_env()),
          k not in keep,
          not Map.has_key?(env, k),
          do: {String.to_charlist(k), false}

    removed ++ Enum.map(env, fn {k, v} -> {String.to_charlist(k), String.to_charlist(v)} end)
  end

  defp write(s, message) do
    Port.command(s.port, [JSON.encode_to_iodata!(Map.put(message, :jsonrpc, "2.0")), "\n"], [
      :nosuspend
    ])
  rescue
    ArgumentError -> false
  end

  defp offline(s, reason) do
    if s.pending do
      {_, stage, timer} = s.pending
      Process.cancel_timer(timer)
      if match?({:call, _}, stage), do: GenServer.reply(elem(stage, 1), {:error, reason})
    end

    if s.port && Port.info(s.port), do: Port.close(s.port)
    Process.send_after(self(), :connect, s.delay)

    %{
      s
      | status: :offline,
        tools: [],
        pending: nil,
        port: nil,
        delay: min(5000, s.delay * 2),
        pages: [],
        cursors: MapSet.new(),
        refresh: false
    }
  end
end
