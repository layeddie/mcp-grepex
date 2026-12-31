defmodule McpGrepex.Catalogue do
  @moduledoc """
  Immutable snapshot of available tools. The host replaces it on disconnect
  and enforces permissions and argument validation inside its dispatcher.
  """
  @enforce_keys [:servers, :routes]
  defstruct [:servers, :routes]
  @opaque t :: %__MODULE__{servers: McpGrepex.catalogue(), routes: map()}
  @type dispatcher :: (String.t(), String.t(), map() -> {:ok, term()} | {:error, term()})

  @doc "Validate names and reject ambiguous targets before publishing a snapshot."
  @spec new(McpGrepex.catalogue()) :: {:ok, t()} | {:error, atom()}
  def new(servers) when is_map(servers) do
    with true <- Enum.all?(servers, &valid_server?/1),
         entries = for({server, tools} <- servers, tool <- tools, do: {server, tool}),
         :ok <- validate_tools(entries) do
      routes =
        Map.new(entries, fn {server, %{"name" => name}} ->
          {server <> "__" <> name, {server, name}}
        end)

      if map_size(routes) == length(entries),
        do: {:ok, %__MODULE__{servers: servers, routes: routes}},
        else: {:error, :duplicate_target}
    else
      false -> {:error, :invalid_server}
      error -> error
    end
  end

  defp valid_server?({name, tools}),
    do: valid_name?(name) and not String.contains?(name, "__") and is_list(tools)

  defp validate_tools(entries) do
    if Enum.all?(entries, fn {_, tool} -> is_map(tool) and valid_name?(Map.get(tool, "name")) end),
       do: :ok,
       else: {:error, :invalid_tool}
  end

  defp valid_name?(value), do: is_binary(value) and Regex.match?(~r/\A[a-zA-Z0-9_.-]+\z/, value)

  @doc "Search the same snapshot used for dispatch."
  @spec discover(t(), [String.t()], keyword()) :: {McpGrepex.outcome(), [McpGrepex.hit()]}
  def discover(%__MODULE__{servers: servers}, keywords, opts \\ []),
    do: McpGrepex.discover(servers, keywords, opts)

  @doc "Dispatch a known target once through the host's callback."
  @spec invoke(t(), String.t(), map(), dispatcher()) :: {:ok, term()} | {:error, term()}
  def invoke(%__MODULE__{routes: routes}, target, params, dispatch) when is_map(params) do
    case Map.fetch(routes, target) do
      {:ok, {server, name}} -> dispatch.(server, name, params)
      :error -> {:error, :unknown_target}
    end
  end
end
