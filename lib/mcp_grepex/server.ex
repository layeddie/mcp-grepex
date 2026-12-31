defmodule McpGrepex.Server do
  @moduledoc "Local MCP stdio executable for a trusted configuration of upstream commands."
  alias McpGrepex.{Stdio, Session, Config}

  @tools [
    %{
      name: "search_mcp_tool",
      description:
        "Find available tools by keywords. Review targets and schemas before invoking.",
      inputSchema: %{
        type: "object",
        properties: %{
          service: %{
            type: "string",
            minLength: 1,
            description:
              "When a service is named, use its exact name here and search by operation keywords."
          },
          keywords: %{type: "array", items: %{type: "string"}}
        },
        required: ["keywords"]
      }
    },
    %{
      name: "invoke_this_tool",
      description: "Call an authorised target from search with its input parameters.",
      inputSchema: %{
        type: "object",
        properties: %{target: %{type: "string"}, params: %{type: "object"}},
        required: ["target", "params"]
      }
    },
    %{
      name: "check_mcp_status",
      description: "Show upstream availability and tool counts.",
      inputSchema: %{type: "object", properties: %{}}
    }
  ]

  @doc "Run the newline-delimited JSON-RPC server until stdin closes."
  @spec main([String.t()]) :: :ok
  def main(args) do
    :ok = :io.setopts(:standard_io, encoding: :unicode)
    :logger.set_primary_config(:level, :none)
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)

    args =
      Enum.with_index(args)
      |> Enum.flat_map(fn {arg, i} ->
        if arg == "--call-log" and String.starts_with?(Enum.at(args, i + 1, "--"), "--"),
          do: [arg, "call_log.jsonl"],
          else: [arg]
      end)

    ctx =
      try do
        {opts, [], []} =
          OptionParser.parse(args, strict: [config: :string, call_log: :string, b12: :boolean])

        cfg = Config.load(Keyword.fetch!(opts, :config))

        log = if opts[:call_log], do: Path.expand(opts[:call_log], Path.dirname(cfg.path))

        Session.open(cfg, log) |> Map.put(:reference, !opts[:b12])
      rescue
        e in ArgumentError ->
          IO.puts(:stderr, Exception.message(e))
          System.halt(2)

        _ ->
          IO.puts(
            :stderr,
            "Usage: mcp-grepex --config FILE [--call-log [PATH]] [--b12]. Check config and output paths."
          )

          System.halt(2)
      end

    {:ok, workers} = Task.Supervisor.start_link(max_children: 32)

    try do
      IO.stream(:stdio, :line)
      |> Enum.reduce(:new, fn line, phase ->
        case JSON.decode(line) do
          {:ok,
           %{
             "jsonrpc" => "2.0",
             "id" => id,
             "method" => "tools/call",
             "params" => %{"name" => "invoke_this_tool"} = params
           }}
          when phase == :ready ->
            case Task.Supervisor.start_child(workers, fn ->
                   {reply, _} = handle("tools/call", params, ctx, :ready)
                   send_reply(id, reply)
                 end) do
              {:ok, _} -> :ok
              _ -> send_reply(id, error(-32000, "Busy"))
            end

            phase

          {:ok, %{"jsonrpc" => "2.0", "id" => id, "method" => method} = msg} ->
            {response, next} = handle(method, Map.get(msg, "params", %{}), ctx, phase)
            send_reply(id, response)
            next

          {:ok, %{"jsonrpc" => "2.0", "method" => "notifications/initialized"}}
          when phase == :initializing ->
            send(ctx.watcher, :listen)
            :ready

          {:ok, %{"method" => _}} ->
            phase

          {:ok, _} ->
            send_reply(nil, error(-32600, "Invalid request"))
            phase

          _ ->
            send_reply(nil, error(-32700, "Parse error"))
            phase
        end
      end)

      :ok
    after
      Supervisor.stop(workers)
      Session.close(ctx)
    end
  end

  defp send_reply(id, reply),
    do: IO.puts(JSON.encode!(Map.merge(reply, %{id: id, jsonrpc: "2.0"})))

  defp error(code, message), do: %{error: %{code: code, message: message}}

  defp handle("initialize", params, ctx, :new) do
    # Yoke 0.31.1 lists tools without sending notifications/initialized.
    {version, phase} =
      case params do
        %{"protocolVersion" => "2024-11-05", "clientInfo" => %{"name" => "Yoke-Elixir"}} ->
          {"2024-11-05", :ready}

        %{"protocolVersion" => v} when v in ["2024-11-05", "2025-03-26", "2025-06-18"] ->
          {v, :initializing}

        _ ->
          {"2025-11-25", :initializing}
      end

    Session.record(ctx, %{kind: "session", protocol: version})

    {%{
       result: %{
         protocolVersion: version,
         capabilities: %{tools: %{listChanged: true}},
         serverInfo: %{name: "mcp-grepex", version: "0.1.0"}
       }
     }, phase}
  end

  defp handle("ping", _, _, phase), do: {%{result: %{}}, phase}

  defp handle("tools/list", _, ctx, :ready) do
    [search | other] = @tools
    search = %{search | description: search.description <> " " <> Session.services(ctx)}
    {%{result: %{tools: [search | other]}}, :ready}
  end

  defp handle("tools/call", %{"name" => name} = params, ctx, :ready) do
    start = System.monotonic_time(:millisecond)
    args = Map.get(params, "arguments", %{})
    reply = call(name, args, ctx)
    Session.log_call(ctx, name, args, reply, start)
    {reply, :ready}
  end

  defp handle("tools/call", _, _, :ready), do: {invalid(), :ready}
  defp handle(_, _, _, phase), do: {error(-32601, "Method unavailable"), phase}
  defp invalid, do: error(-32602, "Invalid tool or arguments")

  defp call("check_mcp_status", args, %{pool: pool}) when is_map(args) do
    # Yoke adds session context even to calls with no tool arguments.
    if Map.drop(args, ["_session_id", "_session_cwd"]) == %{},
      do: content(Stdio.status(pool)),
      else: invalid()
  end

  defp call("search_mcp_tool", %{"keywords" => terms} = args, ctx) when is_list(terms) do
    opts = if Map.has_key?(args, "service"), do: [service: args["service"]], else: []

    if Enum.all?(terms, &is_binary/1) and
         (opts == [] or (is_binary(opts[:service]) and String.trim(opts[:service]) != "")) do
      opts =
        opts ++
          [
            threshold: ctx.settings["threshold"],
            fallback_sample_size: ctx.settings["fallback_sample_size"],
            reference: ctx.reference
          ]

      {kind, hits} = Stdio.discover(ctx.pool, terms, opts)

      hits =
        Enum.map(hits, fn hit ->
          if get_in(hit.tool, ["annotations", "destructiveHint"]) == true,
            do: Map.put(hit, :destructive, true),
            else: hit
        end)

      result = %{kind: kind, hits: hits}

      case kind do
        :matches ->
          content(result)

        :partial ->
          lines =
            for {name, _, {:ready, tools}} <- Stdio.snapshots(ctx.pool),
                opts[:service] in [nil, name],
                tool <- tools,
                do: String.downcase(McpGrepex.index_line(name, tool))

          terms =
            terms
            |> Enum.map(&String.downcase(String.trim(&1)))
            |> Enum.reject(&(&1 == ""))
            |> Enum.uniq()

          counts =
            Map.new(terms, fn term -> {term, Enum.count(lines, &String.contains?(&1, term))} end)

          marked =
            Enum.map(hits, fn hit ->
              [server, _] = String.split(hit.target, "__", parts: 2)
              line = String.downcase(McpGrepex.index_line(server, hit.tool))
              if String.contains?(line, terms), do: hit, else: Map.put(hit, :loose, true)
            end)

          content(Map.merge(result, %{hits: marked, keyword_hits: counts}))

        _ ->
          content(
            Map.merge(result, %{
              services: Session.services(ctx),
              hint: "Search with one or two specific keywords and an optional service name."
            })
          )
      end
    else
      invalid()
    end
  end

  defp call("invoke_this_tool", %{"target" => target, "params" => params}, %{pool: pool})
       when is_binary(target) and is_map(params) do
    case Stdio.invoke(pool, target, params) do
      {:ok, result} ->
        %{result: result}

      {:error, {:rpc, rpc}} ->
        content(%{error: rpc}, true)

      {:error, :unknown_target} ->
        service = hd(String.split(target, "__", parts: 2))

        case Stdio.status(pool)[service] do
          %{status: status} when status != :ready ->
            content(%{error: "Service unavailable. Check upstream status."}, true)

          _ ->
            content(
              %{
                error: "unknown_target",
                hint: "Use a server__tool target returned by search_mcp_tool."
              },
              true
            )
        end

      {:error, reason} ->
        content(%{error: inspect(reason)}, true)
    end
  end

  defp call(_, _, _), do: invalid()

  defp content(value, failed \\ false),
    do: %{result: %{content: [%{type: "text", text: JSON.encode!(value)}], isError: failed}}
end
