defmodule McpGrepex.StdioTest do
  use ExUnit.Case, async: true
  alias McpGrepex.Stdio

  setup do
    servers =
      for name <- ["alpha", "beta"], into: %{} do
        {name, ["python3", Path.expand("benchmarks/fixture.py"), name, "--paginate"]}
      end

    pool = start_supervised!({Stdio, servers})
    eventually(fn -> Enum.all?(Stdio.status(pool), fn {_, s} -> s.tools == 2 end) end)
    %{pool: pool}
  end

  test "service filters the live snapshot without changing unscoped discovery", %{pool: pool} do
    assert {:matches, [%{target: "beta__echo"}]} = Stdio.discover(pool, ["echo"], service: "beta")
    assert {:unknown_service, []} = Stdio.discover(pool, ["echo"], service: "missing")
    assert {:matches, [_, _]} = Stdio.discover(pool, ["echo"])
  end

  test "paginated discovery, structured errors and recovery", %{pool: pool} do
    assert {:matches, [%{target: "alpha__repeat"}]} = Stdio.discover(pool, ["alpha", "repeat"])
    assert {:ok, %{"isError" => true}} = Stdio.invoke(pool, "alpha__echo", %{})
    assert {:error, {:rpc, %{"code" => -32602, "data" => 42}}} = call(pool, "alpha", "rpc_error")
    assert {:error, :closed} = call(pool, "beta", "disconnect")
    assert {:matches, [%{target: "alpha__echo"}]} = Stdio.discover(pool, ["echo"])

    assert {:ok, %{"content" => [%{"text" => "alpha: still here"}]}} =
             call(pool, "alpha", "still here")

    eventually(fn -> Stdio.status(pool)["beta"].status == :ready end)
    assert {:ok, %{"content" => [%{"text" => "beta: back"}]}} = call(pool, "beta", "back")
  end

  test "timeout only disconnects the slow server", %{pool: pool} do
    assert {:error, :timeout} = Stdio.invoke(pool, "beta__echo", %{"message" => "slow"}, 30)
    assert {:error, :unknown_target} = call(pool, "beta", "stale")
    assert {:ok, _} = call(pool, "alpha", "ready")
    eventually(fn -> Stdio.status(pool)["beta"].status == :ready end)
  end

  test "refreshes all pages after a list change during a call", %{pool: pool} do
    assert {:ok, _} = call(pool, "alpha", "refresh")
    eventually(fn -> Stdio.status(pool)["alpha"].tools == 3 end)
    assert {:matches, [%{target: "alpha__extra"}]} = Stdio.discover(pool, ["extra"])
  end

  defp call(pool, name, message),
    do: Stdio.invoke(pool, name <> "__echo", %{"message" => message})

  defp eventually(fun, attempts \\ 200)
  defp eventually(fun, 0), do: assert(fun.())

  defp eventually(fun, attempts) do
    unless fun.() do
      Process.sleep(20)
      eventually(fun, attempts - 1)
    end
  end
end
