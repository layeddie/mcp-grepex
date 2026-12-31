ids = [:loader, :manager, :tasks, :sessions]
children = for id <- ids, do: Supervisor.child_spec({Agent, fn -> id end}, id: id)
{:ok, sup} = Supervisor.start_link(children, strategy: :rest_for_one)
snapshot = fn -> Map.new(Supervisor.which_children(sup), fn {id,pid,_,_} -> {id,pid} end) end
before = snapshot.()
Process.exit(before.manager, :kill)
Enum.reduce_while(1..100,nil,fn _,_ ->
  now = snapshot.()
  if now.manager != before.manager and is_pid(now.manager), do: {:halt, now}, else: (Process.sleep(10); {:cont,nil})
end) |> then(fn now ->
  [:manager,:tasks,:sessions] = Enum.filter(ids,&(before[&1] != now[&1]))
  IO.puts("Changed PIDs: manager, tasks, sessions. Loader unchanged.")
end)
Supervisor.stop(sup)
