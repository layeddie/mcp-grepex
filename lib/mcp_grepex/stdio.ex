defmodule McpGrepex.Stdio do
  @moduledoc """
  Supervisor for a fixed map of trusted local MCP server commands.
  Connections initialise asynchronously. Commands inherit the host environment.
  """
  use Supervisor
  alias McpGrepex.{Catalogue, Connection}

  @doc "Start one independent connection per server."
  @spec start_link(map()) :: Supervisor.on_start()
  def start_link(servers), do: Supervisor.start_link(__MODULE__, servers)

  @impl true
  def init(servers) do
    {:ok, _} = Catalogue.new(Map.new(servers, fn {name, _} -> {name, []} end))

    children =
      for {name, [command | args]} <- servers do
        Supervisor.child_spec({Connection, {name, command, args}}, id: name)
      end

    Supervisor.init(children, strategy: :one_for_one)
  end

  @doc "Return per-server status without waiting for upstream I/O."
  @spec status(pid()) :: map()
  def status(pool),
    do:
      Map.new(snapshots(pool), fn {name, _, {status, tools}} ->
        {name, %{status: status, tools: length(tools)}}
      end)

  @doc "Discover tools on currently available servers."
  @spec discover(pid(), [String.t()], keyword()) :: {McpGrepex.outcome(), [McpGrepex.hit()]}
  def discover(pool, terms, opts \\ []) do
    {catalogue, _} = live(pool)
    Catalogue.discover(catalogue, terms, opts)
  end

  @doc "Call one target once. A timeout leaves the outcome unknown."
  @spec invoke(pid(), String.t(), map(), pos_integer()) :: {:ok, map()} | {:error, term()}
  def invoke(pool, target, args, timeout \\ 5000) when is_integer(timeout) and timeout > 0 do
    {catalogue, workers} = live(pool)

    Catalogue.invoke(catalogue, target, args, fn server, name, params ->
      request(workers[server], {:invoke, name, params, timeout}, timeout + 500)
    end)
  end

  defp live(pool) do
    entries = snapshots(pool)
    tools = for {name, _, {:ready, list}} <- entries, into: %{}, do: {name, list}
    {:ok, catalogue} = Catalogue.new(tools)
    {catalogue, Map.new(entries, fn {name, pid, _} -> {name, pid} end)}
  end

  defp snapshots(pool) do
    for {name, pid, _, _} <- Supervisor.which_children(pool) do
      case request(pid, :snapshot, 500) do
        {:error, _} -> {name, pid, {:offline, []}}
        snapshot -> {name, pid, snapshot}
      end
    end
  end

  defp request(pid, msg, timeout) when is_pid(pid) do
    GenServer.call(pid, msg, timeout)
  catch
    :exit, {:timeout, _} -> {:error, :timeout}
    :exit, _ -> {:error, :closed}
  end

  defp request(_, _, _), do: {:error, :closed}
end
