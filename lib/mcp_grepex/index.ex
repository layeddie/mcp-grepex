defmodule McpGrepex.Index do
  @moduledoc false
  def save(dir, name, tools) do
    path = Path.join(dir, name <> ".jsonl")

    if tools == [],
      do: File.rm(path),
      else: atomic(path, Enum.map(tools, &[McpGrepex.index_line(name, &1), "\n"]))
  end

  def status(dir, status) do
    atomic(Path.join(dir, "_status.json"), JSON.encode!(%{servers: status}))
  end

  defp atomic(path, data) do
    tmp = path <> "." <> Base.url_encode64(:crypto.strong_rand_bytes(12))

    try do
      File.write!(tmp, data, [:exclusive])
      File.chmod!(tmp, 0o600)
      File.rename!(tmp, path)
    after
      File.rm(tmp)
    end
  end
end
