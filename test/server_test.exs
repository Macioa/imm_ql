defmodule ImmQL.ServerTest do
  use Demo.DataCase
  import Plug.Test
  import Plug.Conn

  @query "{ listUsers { email } }"

  defp call(conn), do: ImmQL.Plug.call(conn, ImmQL.Plug.init(Demo.Scoped))

  defp post_json(body, type \\ "application/json") do
    conn(:post, "/", body)
    |> put_req_header("content-type", type)
    |> put_req_header("authorization", "account 1")
  end

  defp request(port, path \\ "/") do
    :inets.start()
    body = JSON.encode!(%{query: @query})
    headers = [{~c"authorization", ~c"account 1"}]
    url = ~c"http://127.0.0.1:#{port}#{path}"

    {:ok, {{_, status, _}, _, body}} =
      :httpc.request(:post, {url, headers, ~c"application/json", body}, [], [])

    {status, body |> IO.iodata_to_binary() |> JSON.decode!()}
  end

  test "Plug: a raw body, and one Plug.Parsers read" do
    user()
    body = JSON.encode!(%{query: @query})
    assert %{status: 200, resp_body: raw} = call(post_json(body))
    assert JSON.decode!(raw) == %{"data" => %{"listUsers" => [%{"email" => "a@b.c"}]}}

    parsers = Plug.Parsers.init(parsers: [:json], json_decoder: JSON)

    assert %{status: 200, resp_body: ^raw} =
             body |> post_json() |> Plug.Parsers.call(parsers) |> call()
  end

  test "Plug: refuses what isn't a JSON post from a known actor" do
    body = JSON.encode!(%{query: @query})
    assert call(post_json(body, "text/plain")).status == 415
    assert call(post_json(body, "application/x-www-form-urlencoded")).status == 415
    assert call(conn(:get, "/?query=x")).status == 405
    assert call(post_json("[]")).status == 400
    assert call(post_json("{")).status == 400
    assert call(post_json("{}")).status == 400

    assert body |> post_json() |> delete_req_header("authorization") |> call() |> Map.get(:status) ==
             401
  end

  defmodule Router do
    use Plug.Router
    plug :match
    plug :dispatch
    forward "/graphql", to: ImmQL.Plug, init_opts: Demo.Scoped
  end

  test "a standalone Bandit server" do
    user()
    server = start_supervised!({Bandit, plug: Router, port: 0, ip: :loopback, startup_log: false})
    {:ok, {_, port}} = ThousandIsland.listener_info(server)
    assert {200, %{"data" => %{"listUsers" => [_]}}} = request(port, "/graphql")
  end

  # An HTTP server of one socket, to show that nothing but run/2 is needed
  test "a server without Plug" do
    user()
    {:ok, socket} = :gen_tcp.listen(0, [:binary, packet: :http_bin, active: false])
    {:ok, port} = :inet.port(socket)
    start_supervised!({Task, fn -> serve(socket) end})
    assert {200, %{"data" => %{"listUsers" => [%{"email" => "a@b.c"}]}}} = request(port)
  end

  defp serve(socket) do
    {:ok, client} = :gen_tcp.accept(socket)
    {:ok, {:http_request, :POST, _, _}} = :gen_tcp.recv(client, 0)
    headers = headers(client, %{})
    :inet.setopts(client, packet: :raw)
    {:ok, body} = :gen_tcp.recv(client, String.to_integer(headers["content-length"]))
    reply = body |> JSON.decode!() |> Demo.Scoped.run(headers) |> JSON.encode!()

    :gen_tcp.send(
      client,
      "HTTP/1.1 200 OK\r\ncontent-length: #{byte_size(reply)}\r\n\r\n#{reply}"
    )
  end

  defp headers(client, headers) do
    case :gen_tcp.recv(client, 0) do
      {:ok, {:http_header, _, name, _, value}} ->
        headers(client, Map.put(headers, name |> to_string() |> String.downcase(), value))

      {:ok, :http_eoh} ->
        headers
    end
  end
end
