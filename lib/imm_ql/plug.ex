defmodule ImmQL.Plug do
  @moduledoc """
  Serves a GraphQL module from any Plug server. Optional: `run/2` works without it.

      forward "/graphql", to: ImmQL.Plug, init_opts: MyApp.GraphQL

  The conn goes to your auth module. Only JSON posts are taken, so a form on another site can't
  use a visitor's cookies.
  """

  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(module), do: module

  @impl true
  def call(%{method: "POST"} = conn, module) do
    if json?(conn) do
      case params(conn) do
        {:ok, params, conn} -> respond(conn, module.run(params, conn))
        {:error, conn} -> respond(conn, 400, error("the body is not a JSON object"))
      end
    else
      respond(conn, 415, error("send the query as application/json"))
    end
  end

  def call(conn, _module) do
    conn |> put_resp_header("allow", "POST") |> respond(405, error("send the query as a POST"))
  end

  defp json?(conn) do
    with [type | _] <- get_req_header(conn, "content-type"),
         {:ok, "application", "json", _} <- Plug.Conn.Utils.content_type(type) do
      true
    else
      _ -> false
    end
  end

  # Plug.Parsers may have read the body already
  defp params(%{body_params: %Plug.Conn.Unfetched{}} = conn) do
    case read_body(conn) do
      {:ok, body, conn} -> decode(JSON.decode(body), conn)
      {:more, _part, conn} -> {:error, conn}
      {:error, _reason} -> {:error, conn}
    end
  end

  defp params(conn), do: {:ok, conn.body_params, conn}

  defp decode({:ok, params}, conn) when is_map(params), do: {:ok, params, conn}
  defp decode(_, conn), do: {:error, conn}

  defp respond(conn, result), do: respond(conn, status(result), result)

  defp respond(conn, status, result) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, JSON.encode!(result))
    |> halt()
  end

  defp status(%{errors: [%{extensions: %{code: "UNAUTHENTICATED"}} | _]}), do: 401
  defp status(%{errors: [%{extensions: %{code: "BAD_REQUEST"}} | _]}), do: 400
  defp status(_result), do: 200

  defp error(message), do: %{errors: [%{message: message}]}
end
