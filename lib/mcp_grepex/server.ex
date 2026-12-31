defmodule McpGrepex.Server do
  @moduledoc "Local MCP stdio executable for a trusted configuration of upstream commands."
  alias McpGrepex.Stdio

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
  def main(["--config", path]) do
    :logger.set_primary_config(:level, :none)
    %{"mcpServers" => specs} = path |> File.read!() |> JSON.decode!()

    servers =
      Map.new(specs, fn {name, %{"command" => command} = spec} ->
        unless Map.keys(spec) -- ["command", "args"] == [],
          do: raise(ArgumentError, "only command and args are supported")

        {name, [command | Map.get(spec, "args", [])]}
      end)

    {:ok, pool} = Stdio.start_link(servers)

    try do
      IO.stream(:stdio, :line)
      |> Enum.reduce(:new, fn line, phase ->
        case JSON.decode(line) do
          {:ok, %{"jsonrpc" => "2.0", "id" => id, "method" => method} = msg} ->
            {response, next} = handle(method, Map.get(msg, "params", %{}), pool, phase)
            send_reply(id, response)
            next

          {:ok, %{"jsonrpc" => "2.0", "method" => "notifications/initialized"}}
          when phase == :initializing ->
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
      Supervisor.stop(pool)
    end
  end

  def main(_) do
    IO.puts(:stderr, "Usage: mcp-grepex --config FILE")
    System.halt(2)
  end

  defp send_reply(id, reply),
    do: IO.puts(JSON.encode!(Map.merge(reply, %{id: id, jsonrpc: "2.0"})))

  defp error(code, message), do: %{error: %{code: code, message: message}}

  defp handle("initialize", params, _, :new) do
    # Yoke 0.31.1 lists tools without sending notifications/initialized.
    {version, phase} =
      case params do
        %{"protocolVersion" => "2024-11-05", "clientInfo" => %{"name" => "Yoke-Elixir"}} ->
          {"2024-11-05", :ready}

        _ ->
          {"2025-11-25", :initializing}
      end

    {%{
       result: %{
         protocolVersion: version,
         capabilities: %{tools: %{}},
         serverInfo: %{name: "mcp-grepex", version: "0.1.0"}
       }
     }, phase}
  end

  defp handle("ping", _, _, phase), do: {%{result: %{}}, phase}
  defp handle("tools/list", _, _, :ready), do: {%{result: %{tools: @tools}}, :ready}

  defp handle("tools/call", %{"name" => name} = params, pool, :ready),
    do: {call(name, Map.get(params, "arguments", %{}), pool), :ready}

  defp handle("tools/call", _, _, :ready), do: {invalid(), :ready}
  defp handle(_, _, _, phase), do: {error(-32601, "Method unavailable"), phase}
  defp invalid, do: error(-32602, "Invalid tool or arguments")

  defp call("check_mcp_status", args, pool) when is_map(args) do
    # Yoke adds session context even to calls with no tool arguments.
    if Map.drop(args, ["_session_id", "_session_cwd"]) == %{},
      do: content(Stdio.status(pool)),
      else: invalid()
  end

  defp call("search_mcp_tool", %{"keywords" => terms} = args, pool) when is_list(terms) do
    opts = if Map.has_key?(args, "service"), do: [service: args["service"]], else: []

    if Enum.all?(terms, &is_binary/1) and
         (opts == [] or (is_binary(opts[:service]) and String.trim(opts[:service]) != "")) do
      {kind, hits} = Stdio.discover(pool, terms, opts)
      content(%{kind: kind, hits: hits})
    else
      invalid()
    end
  end

  defp call("invoke_this_tool", %{"target" => target, "params" => params}, pool)
       when is_binary(target) and is_map(params) do
    case Stdio.invoke(pool, target, params) do
      {:ok, result} -> %{result: result}
      {:error, {:rpc, rpc}} -> content(%{error: rpc}, true)
      {:error, reason} -> content(%{error: reason}, true)
    end
  end

  defp call(_, _, _), do: invalid()

  defp content(value, failed \\ false),
    do: %{result: %{content: [%{type: "text", text: JSON.encode!(value)}], isError: failed}}
end
