defmodule McpGrepex do
  @moduledoc """
  Searches MCP tool definitions grouped by server name.
  Callers supply a snapshot containing only available servers.
  """

  @type catalogue :: %{String.t() => [map()]}
  @type hit :: %{target: String.t(), tool: map()}

  @doc """
  Matches every nonblank keyword against the server and JSON tool definition.
  Results retain upstream order within each server.

      iex> McpGrepex.search(%{"git" => [%{"name" => "status"}]}, ["STAT"])
      [%{target: "git__status", tool: %{"name" => "status"}}]
  """
  @spec search(catalogue(), [String.t()]) :: [hit()]
  def search(catalogue, keywords) do
    {terms, scored} = score(catalogue, keywords)
    for {count, hit} <- scored, count == length(terms), do: hit
  end

  @type outcome ::
          :matches | :partial | :empty_keywords | :signpost | :over_threshold | :unknown_service

  @doc """
  Returns a discovery outcome and ordered hits. More than 30 full matches
  return a bounded sample for refinement. With no full matches, show up to 10 partial results.
  Whole keywords take priority over fragments in partial results.
  Full matches prioritise a tool name equal to the keywords joined with underscores.
  Set `:service` to an exact server name to restrict all matching and fallback results.
  Override these limits with `:threshold` and `:fallback_sample_size`.
  """
  @spec discover(catalogue(), [String.t()], keyword()) :: {outcome(), [hit()]}
  def discover(catalogue, keywords, opts \\ []) do
    threshold = Keyword.get(opts, :threshold, 30)
    limit = Keyword.get(opts, :fallback_sample_size, 10)

    unless is_integer(threshold) and threshold > 0 and is_integer(limit) and limit > 0 do
      raise ArgumentError, "search limits must be positive integers"
    end

    case Keyword.fetch(opts, :service) do
      :error ->
        discover_in(catalogue, keywords, threshold, limit, Keyword.get(opts, :reference, false))

      {:ok, service} when is_map_key(catalogue, service) ->
        discover_in(
          Map.take(catalogue, [service]),
          keywords,
          threshold,
          limit,
          Keyword.get(opts, :reference, false)
        )

      {:ok, _} ->
        {:unknown_service, []}
    end
  end

  defp discover_in(catalogue, keywords, threshold, limit, reference) do
    {terms, scored} = score(catalogue, keywords, reference)
    required = length(terms)
    matches = for {^required, hit} <- scored, do: hit

    cond do
      terms == [] ->
        {:empty_keywords, []}

      reference and length(matches) > threshold ->
        {:over_threshold, []}

      reference and matches != [] ->
        {:matches, matches}

      length(matches) > threshold ->
        {:over_threshold, McpGrepex.Sample.select(matches, terms, min(limit, threshold))}

      matches != [] ->
        identifier = Enum.join(terms, "_")
        {exact, others} = Enum.split_with(matches, &(fold(&1.tool["name"]) == identifier))
        {:matches, exact ++ others}

      true ->
        primary =
          if not reference and length(scored) > limit,
            do: McpGrepex.Sample.select(Enum.map(scored, &elem(&1, 1)), terms, limit),
            else: ranked(scored, limit)

        extra = fragment_hits(catalogue, keywords, primary, limit - length(primary), reference)

        case primary ++ extra do
          [] -> {:signpost, []}
          hits -> {:partial, hits}
        end
    end
  end

  defp ranked(scored, limit) do
    scored |> Enum.sort_by(&elem(&1, 0), :desc) |> Enum.take(limit) |> Enum.map(&elem(&1, 1))
  end

  # Peng Qian's grep-mcp-tools v0.1.0, search.py (D-36).
  defp fragment_hits(_, _, _, 0, _), do: []

  defp fragment_hits(catalogue, keywords, primary, remaining, reference) do
    fragments = Enum.flat_map(keywords, &fragments/1)
    seen = MapSet.new(primary, & &1.target)
    {_, scored} = score(catalogue, fragments, reference)

    scored
    |> Enum.reject(fn {_, hit} -> MapSet.member?(seen, hit.target) end)
    |> ranked(remaining)
  end

  defp fragments(keyword) do
    whole = keyword |> String.trim() |> fold()

    ~r/[A-Za-z0-9]+|[一-鿿]+/u
    |> Regex.scan(keyword)
    |> Enum.flat_map(fn
      [<<c::utf8, _::binary>> = text] when c in 0x4E00..0x9FFF ->
        text |> String.codepoints() |> Enum.chunk_every(2, 1, :discard) |> Enum.map(&Enum.join/1)

      [text] ->
        Regex.split(~r/(?<=[a-z0-9])(?=[A-Z])/, text)
    end)
    |> Enum.reject(&(String.length(&1) < 2 or fold(&1) == whole))
  end

  defp score(catalogue, keywords, reference \\ false) do
    terms =
      keywords
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.map(&fold/1)
      |> Enum.uniq()

    scored =
      for {server, tools} <- Enum.sort_by(catalogue, &elem(&1, 0)),
          terms != [],
          %{"name" => name} = tool <- tools,
          line =
            fold(
              if(reference,
                do: index_line(server, tool),
                else: JSON.encode!(%{server: server, tool: tool})
              )
            ),
          count = Enum.count(terms, &String.contains?(line, &1)),
          count > 0 do
        {count, %{target: server <> "__" <> name, tool: tool}}
      end

    {terms, scored}
  end

  @doc false
  def index_line(server, tool) do
    Map.new(~w(name title description inputSchema annotations), &{&1, tool[&1]})
    |> Map.put("server", server)
    |> JSON.encode!()
  end

  defp fold(value), do: value |> :string.casefold() |> IO.chardata_to_string()
end
