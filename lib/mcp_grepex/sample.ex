defmodule McpGrepex.Sample do
  @moduledoc false
  # Adapted from Peng Qian's grep-mcp-tools, search.py D-41 (MIT).
  def select(hits, terms, limit) do
    rows = Enum.map(hits, &candidate(&1, terms))

    reserved =
      Enum.reduce(terms, [], fn term, chosen ->
        if length(chosen) == limit or Enum.any?(chosen, &(term in &1.terms)) do
          chosen
        else
          pool = Enum.filter(rows, &(term in &1.terms))

          case Enum.min_by(pool, &{-length(&1.terms), -&1.weight}, fn -> nil end) do
            nil -> chosen
            best -> chosen ++ [best]
          end
        end
      end)

    rows
    |> Enum.group_by(&length(&1.terms))
    |> Enum.sort_by(&elem(&1, 0), :desc)
    |> Enum.reduce(reserved, fn {_, layer}, chosen ->
      rotate(layer, terms, chosen, limit)
    end)
    |> Enum.sort_by(&length(&1.terms), :desc)
    |> Enum.map(& &1.hit)
  end

  defp rotate(_, _, chosen, limit) when length(chosen) >= limit, do: chosen

  defp rotate(layer, terms, chosen, limit) do
    next =
      Enum.reduce_while(terms, chosen, fn term, acc ->
        if length(acc) == limit do
          {:halt, acc}
        else
          seen = for row <- acc, term in row.terms, do: row.family
          pool = for row <- layer, term in row.terms, row not in acc, do: row

          case Enum.min_by(pool, &{&1.family in seen, -&1.weight}, fn -> nil end) do
            nil -> {:cont, acc}
            best -> {:cont, acc ++ [best]}
          end
        end
      end)

    if next == chosen, do: chosen, else: rotate(layer, terms, next, limit)
  end

  defp candidate(%{target: target, tool: tool} = hit, terms) do
    server = String.replace_suffix(target, "__" <> tool["name"], "")
    line = fold(JSON.encode!(%{server: server, tool: tool}))
    matched = Enum.filter(terms, &String.contains?(line, &1))

    fields =
      for {key, weight} <- [{"name", 4}, {"title", 3}, {"description", 2}],
          is_binary(tool[key]),
          do: {fold(tool[key]), weight}

    weight =
      Enum.sum_by(matched, fn term ->
        Enum.find_value(fields, 1, fn {field, value} ->
          if String.contains?(field, term), do: value
        end)
      end)

    family = {server, tool["name"] |> String.split("_", parts: 3) |> Enum.take(2)}
    %{hit: hit, terms: matched, weight: weight, family: family}
  end

  defp fold(value), do: value |> :string.casefold() |> IO.chardata_to_string()
end
