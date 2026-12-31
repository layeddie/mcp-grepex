defmodule GrepexTrial do
  @moduledoc """
  Interactive Yoke discovery trial. Keep the concrete tools registered, and
  translate a selected target before Yoke's plan and permission checks.
  """
  alias McpGrepex.Catalogue
  alias Yoke.Plugin.Loader

  defp enabled?(tools) do
    Enum.any?(tools, &(&1.name == "search_ragex")) and
      Enum.any?(tools, &(&1.name == "invoke_ragex")) and
      Enum.any?(tools, &String.starts_with?(&1.name, "mcp_ragex_"))
  end

  def prepare(messages, tools), do: {messages, visible(tools)}

  def resolve_batch(calls, tools) do
    if enabled?(tools), do: Enum.map(calls, &resolve(&1, tools)), else: calls
  end

  def tools do
    [
      %{
        name: "search_ragex",
        description:
          "Discover Ragex MCP tools (mcp_ragex_*) for code intelligence. For direct callers use keywords [\"find_callers\"], for outgoing calls [\"query_graph\"]. Returns schemas only. Run a returned target with invoke_ragex.",
        parameters: %{
          type: "object",
          properties: %{keywords: %{type: "array", items: %{type: "string"}}},
          required: ["keywords"]
        },
        execute: &search/1
      },
      %{
        name: "invoke_ragex",
        description: "Invoke a discovered Ragex target with its original parameters.",
        parameters: %{
          type: "object",
          properties: %{target: %{type: "string"}, params: %{type: "object"}},
          required: ["target", "params"]
        },
        execute: fn _ -> {:error, "Invalid or unavailable Ragex target"} end
      },
      %{
        name: "ragex_status",
        description: "Count registered Ragex tools.",
        parameters: %{type: "object", properties: %{}},
        execute: fn _ ->
          {:ok, JSON.encode!(%{tools: length(definitions(Loader.list_tools()))})}
        end
      }
    ]
  end

  def visible(tools) do
    if enabled?(tools) do
      Enum.reject(tools, &String.starts_with?(&1.name, "mcp_ragex_"))
    else
      tools
    end
  end

  defp definitions(tools) do
    for %{name: "mcp_ragex_" <> name} = tool <- tools do
      %{"name" => name, "description" => tool.description, "inputSchema" => tool.parameters}
    end
  end

  @doc false
  def discovery_definitions(tools) do
    for tool <- definitions(tools) do
      %{tool | "description" => describe(tool["name"], tool["description"], tool["inputSchema"])}
    end
  end

  defp describe("find_callers", description, _) do
    description <>
      " Call graph: incoming calls to a function. For outgoing calls (callees), search query_graph."
  end

  # Ragex exposes outgoing calls as a query mode rather than a separate tool.
  defp describe("query_graph", description, parameters) do
    schema = parameters |> JSON.encode!() |> JSON.decode!()

    if "get_calls" in (get_in(schema, ["properties", "query_type", "enum"]) || []) do
      description <>
        " Call graph: find_callees (outgoing calls, callees) via get_calls. For incoming calls use find_callers."
    else
      description
    end
  end

  defp describe(_, description, _), do: description

  @doc false
  def discover(definitions, terms) do
    with {:ok, catalog} <- Catalogue.new(%{"ragex" => definitions}) do
      by_name = Map.new(definitions, &{&1["name"], &1})
      names = terms |> Enum.map(&String.trim/1) |> Enum.uniq()

      # Yoke's prompt can name capabilities missing from a given release.
      # Suggest related registered tools, never alias their execution.
      requested =
        Enum.map(names, fn name ->
          cond do
            Map.has_key?(by_name, name) -> name
            name == "symbol_references" -> "find_callers"
            name == "symbol_definition" -> "grep"
            true -> nil
          end
        end)

      preferred =
        for name <- Enum.uniq(requested),
            Map.has_key?(by_name, name),
            do: %{target: "ragex__" <> name, tool: by_name[name]}

      cond do
        names != [] and requested == names ->
          {:matches, preferred}

        nil not in requested and preferred != [] ->
          {:partial, preferred}

        true ->
          case Catalogue.discover(catalog, terms) do
            {:partial, hits} -> {:partial, Enum.uniq_by(preferred ++ hits, & &1.target)}
            result -> result
          end
      end
    end
  end

  defp search(%{"keywords" => terms}) when is_list(terms) do
    with true <- Enum.all?(terms, &is_binary/1),
         {kind, hits} when is_list(hits) <-
           discover(discovery_definitions(Loader.list_tools()), terms) do
      hits = Enum.take(hits, 4)

      next =
        if hits == [],
          do: "Retry with one specific capability",
          else: "Call invoke_ragex with a returned target and params matching its inputSchema"

      {:ok, JSON.encode!(%{kind: kind, hits: hits, next: next})}
    else
      _ -> {:error, "Invalid query or catalogue"}
    end
  end

  defp search(_), do: {:error, "Expected a keyword list"}

  # No generic execution callback. The original plugin executor receives
  # only a concrete, registered name and the unwrapped parameters.
  def resolve(
        %{name: "invoke_ragex", arguments: %{"target" => target, "params" => params}} = call,
        tools
      )
      when is_map(params) and is_binary(target) do
    with {:ok, catalog} <- Catalogue.new(%{"ragex" => definitions(tools)}),
         {:ok, name} <-
           Catalogue.invoke(catalog, target, params, fn "ragex", name, _ -> {:ok, name} end) do
      %{call | name: "mcp_ragex_" <> name, arguments: params}
    else
      _ -> call
    end
  end

  def resolve(call, _), do: call
end
