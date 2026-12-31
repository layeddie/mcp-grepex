# Observe handler boundaries only. Never record arguments or tool output.
Code.ensure_loaded!(Ragex.MCP.Handlers.Tools)
path = Path.expand("calls.log")

tracer =
  spawn(fn ->
    loop = fn loop ->
      receive do
        {:trace_ts, pid, :call, {Ragex.MCP.Handlers.Tools, :call_tool, ["graph_stats", _]}, ts} ->
          File.write!(path, "#{inspect(pid)} start #{ts}\n", [:append])

        {:trace_ts, pid, :return_from, {Ragex.MCP.Handlers.Tools, :call_tool, 2}, _, ts} ->
          File.write!(path, "#{inspect(pid)} stop #{ts}\n", [:append])
      end

      loop.(loop)
    end

    loop.(loop)
  end)

:erlang.trace(:all, true, [:call, :monotonic_timestamp, {:tracer, tracer}])

1 =
  :erlang.trace_pattern(
    {Ragex.MCP.Handlers.Tools, :call_tool, 2},
    [{["graph_stats", :_], [], [{:return_trace}]}],
    [:local]
  )
