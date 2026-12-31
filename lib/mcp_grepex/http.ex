defmodule McpGrepex.HTTP do
  @moduledoc false
  use GenServer
  def start_link({name, spec, opts}), do: GenServer.start_link(__MODULE__, {name, spec, opts})

  def init({name, spec, opts}) do
    owner = self()
    spawn_link(fn -> session(owner, spec, opts) end)
    {:ok, %{name: name, status: :connecting, tools: [], worker: nil}}
  end

  def handle_call(:instructions, _, s), do: {:reply, Map.get(s, :instructions), s}
  def handle_call(:snapshot, _, s), do: {:reply, {s.status, s.tools}, s}

  def handle_call({:invoke, name, args, timeout}, from, %{status: :ready} = s) do
    send(s.worker, {:call, from, name, args, System.monotonic_time(:millisecond) + timeout})
    {:noreply, s}
  end

  def handle_call(_, _, s), do: {:reply, {:error, :offline}, s}

  def handle_info({:instructions, text}, s), do: {:noreply, Map.put(s, :instructions, text)}

  def handle_info({:snapshot, status, tools, pid}, s) do
    {:noreply, %{s | status: status, tools: tools, worker: pid}}
  end

  defp session(owner, spec, opts) do
    try do
      Process.put(:url, spec["url"])
      Process.put(:headers, Map.get(spec, "headers", %{}))
      timeout = opts["handshake_timeout"] * 1000

      if spec["type"] == "sse" do
        id = request(:get, nil, timeout)
        Process.put(:stream, id)
        endpoint = URI.merge(spec["url"], await(id, :endpoint, timeout))
        base = URI.parse(spec["url"])

        true =
          {endpoint.scheme, endpoint.host, endpoint.port, endpoint.userinfo} ==
            {base.scheme, base.host, base.port, nil}

        Process.put(:url, URI.to_string(endpoint))
      end

      %{"protocolVersion" => version} =
        info =
        rpc(
          "initialize",
          %{
            protocolVersion: "2025-11-25",
            capabilities: %{},
            clientInfo: %{name: "mcp-grepex", version: "0.1.0"}
          },
          timeout
        )

      send(owner, {:instructions, info["instructions"]})
      true = version in ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"]
      Process.put(:version, version)
      notify("notifications/initialized", timeout)
      refresh(owner, opts)
    catch
      _, _ ->
        send(owner, {:snapshot, :offline, [], self()})
        Process.sleep(1000)
    after
      for key <- [:stream, :active], id = Process.delete(key), do: :httpc.cancel_request(id)
      for key <- [:session, :version, :buffer, :json, :content_type], do: Process.delete(key)
    end

    session(owner, spec, opts)
  end

  defp refresh(owner, opts) do
    tools = pages(%{}, opts["handshake_timeout"] * 1000, [])
    {:ok, _} = McpGrepex.Catalogue.new(%{"http" => tools})
    send(owner, {:snapshot, :ready, tools, self()})
    loop(owner, opts, System.monotonic_time(:millisecond) + opts["refresh_interval"] * 1000)
  end

  defp pages(params, timeout, seen) do
    result = rpc("tools/list", params, timeout)

    case result["nextCursor"] do
      nil ->
        Map.fetch!(result, "tools")

      cursor when is_binary(cursor) and length(seen) < 99 ->
        false = cursor in seen
        result["tools"] ++ pages(%{cursor: cursor}, timeout, [cursor | seen])
    end
  end

  defp loop(owner, opts, deadline) do
    stream = Process.get(:stream)

    receive do
      {:call, from, name, args, expires} ->
        timeout = expires - System.monotonic_time(:millisecond)

        try do
          if timeout <= 0, do: throw({:rpc, %{"message" => "Expired before dispatch"}})
          result = rpc("tools/call", %{name: name, arguments: args}, timeout)
          GenServer.reply(from, {:ok, result})
        catch
          :throw, {:rpc, error} ->
            GenServer.reply(from, {:error, {:rpc, error}})

          _, _ ->
            GenServer.reply(from, {:error, :closed})
            throw(:closed)
        end

        loop(owner, opts, deadline)

      {:http, {^stream, :stream, chunk}} ->
        events(chunk, :idle)
        loop(owner, opts, deadline)

      {:http, {^stream, _, _}} ->
        throw(:closed)

      {:http, {^stream, _}} ->
        throw(:closed)

      :refresh ->
        refresh(owner, opts)

      _ ->
        loop(owner, opts, deadline)
    after
      max(0, deadline - System.monotonic_time(:millisecond)) -> refresh(owner, opts)
    end
  end

  defp request(method, payload, timeout) do
    headers =
      Map.merge(Process.get(:headers), %{
        "accept" => "application/json, text/event-stream",
        "mcp-session-id" => Process.get(:session),
        "mcp-protocol-version" => Process.get(:version)
      })

    headers = for {k, v} <- headers, v != nil, do: {String.to_charlist(k), String.to_charlist(v)}
    url = String.to_charlist(Process.get(:url))

    req =
      if method == :get,
        do: {url, headers},
        else: {url, headers, ~c"application/json", JSON.encode!(payload)}

    ssl = [
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]

    {:ok, id} =
      :httpc.request(
        method,
        req,
        [
          autoredirect: false,
          connect_timeout: timeout,
          timeout: if(method == :get, do: :infinity, else: timeout),
          ssl: ssl
        ],
        sync: false,
        stream: :self,
        body_format: :binary
      )

    id
  end

  defp notify(method, timeout) do
    id = request(:post, %{jsonrpc: "2.0", method: method}, timeout)
    await(id, :notify, timeout)
  end

  defp rpc(method, params, timeout) do
    key = System.unique_integer([:positive])
    id = request(:post, %{jsonrpc: "2.0", id: key, method: method, params: params}, timeout)
    Process.put(:active, id)
    result = await(id, key, timeout)
    Process.delete(:active)
    result
  end

  defp await(id, key, timeout), do: wait(id, key, System.monotonic_time(:millisecond) + timeout)

  defp wait(id, key, deadline) do
    stream = Process.get(:stream, id)

    receive do
      {:http, {^id, :stream_start, headers}} ->
        if sid = List.keyfind(headers, ~c"mcp-session-id", 0),
          do: Process.put(:session, to_string(elem(sid, 1)))

        Process.put(
          :content_type,
          to_string(elem(List.keyfind(headers, ~c"content-type", 0, {nil, ""}), 1))
        )

        wait(id, key, deadline)

      {:http, {^stream, :stream, chunk}} ->
        if String.contains?(Process.get(:content_type, ""), "text/event-stream") do
          case events(chunk, key) do
            nil ->
              wait(id, key, deadline)

            value ->
              if stream == id and key != :endpoint, do: :httpc.cancel_request(id)
              value
          end
        else
          Process.put(:json, Process.get(:json, "") <> chunk)
          wait(id, key, deadline)
        end

      {:http, {^id, :stream_end, _}} ->
        Process.delete(:content_type)
        decode(Process.delete(:json), key)

      {:http, {^id, {{_, code, _}, _, body}}} when code in 200..299 ->
        cond do
          key == :notify -> :ok
          code == 202 -> wait(id, key, deadline)
          true -> decode(body, key)
        end

      {:http, {^id, :stream_end}} ->
        throw(:closed)

      {:http, {^id, _}} ->
        throw(:http_error)
    after
      max(0, deadline - System.monotonic_time(:millisecond)) -> throw(:timeout)
    end
  end

  defp decode(_, :notify), do: :ok

  defp decode(data, key) do
    case JSON.decode!(data) do
      %{"id" => ^key, "result" => result} ->
        result

      %{"id" => ^key, "error" => error} ->
        throw({:rpc, error})

      %{"method" => "notifications/tools/list_changed"} ->
        send(self(), :refresh)
        nil

      _ ->
        nil
    end
  end

  defp events(chunk, key) do
    parts =
      (Process.get(:buffer, "") <> chunk) |> String.replace("\r\n", "\n") |> String.split("\n\n")

    Process.put(:buffer, List.last(parts))

    Enum.find_value(Enum.drop(parts, -1), fn part ->
      data = for "data:" <> line <- String.split(part, "\n"), do: String.trim_leading(line)

      cond do
        data == [] -> nil
        key == :endpoint -> Enum.join(data, "\n")
        true -> decode(Enum.join(data, "\n"), key)
      end
    end)
  end
end
