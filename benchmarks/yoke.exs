# Load only the client and JSON helper from the supplied trusted Yoke escript.
[release] = System.argv()
{:ok, sections} = :escript.extract(String.to_charlist(release), [])
{:ok, files} = :zip.extract(sections[:archive], [:memory])

for mod <- [Yoke.Json, Yoke.MCP.Client] do
  path = ~c"yoke/ebin/#{mod}.beam"
  {^path, binary} = List.keyfind(files, path, 0)
  {:module, ^mod} = :code.load_binary(mod, path, binary)
end

alias Yoke.MCP.Client

{:ok, client} =
  Client.start_link(
    name: "grepex",
    command: Path.expand("mcp-grepex"),
    args: ["--config", "benchmarks/local.json"]
  )

try do
  {:ok, %{"tools" => tools}} = Client.list_mcp_tools(client)
  names = Enum.map(tools, & &1["name"])
  IO.inspect(names, label: "Yoke tools")
  ["search_mcp_tool", "invoke_this_tool", "check_mcp_status"] = names

  call = fn name, args ->
    {:ok, %{"content" => [%{"text" => text}], "isError" => false}} =
      Client.call_mcp_tool(client, name, args)

    text
  end

  true =
    Enum.any?(1..60, fn _ ->
      status = call.("check_mcp_status", %{}) |> JSON.decode!()

      if Enum.all?(["alpha", "beta"], &(status[&1]["tools"] == 2)) do
        true
      else
        Process.sleep(50)
        false
      end
    end)

  # Yoke 0.31.1 adds these after recording the model's original arguments.
  metadata = %{"_session_id" => "fixture-session", "_session_cwd" => "/fixture"}
  expected = call.("check_mcp_status", %{}) |> JSON.decode!()
  ^expected = call.("check_mcp_status", metadata) |> JSON.decode!()

  {:error, %{"code" => -32602}} =
    Client.call_mcp_tool(client, "check_mcp_status", Map.put(metadata, "_dummy", "1"))

  %{"hits" => [%{"target" => "alpha__echo"}, %{"target" => "beta__echo"}]} =
    call.("search_mcp_tool", %{"keywords" => ["echo"]}) |> JSON.decode!()

  "alpha: hello Yoke" =
    call.("invoke_this_tool", %{
      "target" => "alpha__echo",
      "params" => %{"message" => "hello Yoke"}
    })

  IO.puts("PASS: two upstream servers, four tools, alpha: hello Yoke")
after
  GenServer.stop(client)
end
