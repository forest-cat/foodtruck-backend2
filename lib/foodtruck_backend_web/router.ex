defmodule FoodtruckBackendWeb.Router do
  use Plug.Router

  plug Plug.RequestId
  plug Plug.Parsers,
    parsers: [:json],
    pass: ["application/json"],
    json_decoder: Jason

  plug :match
  plug :dispatch

  get "/health" do
    send_json(conn, 200, %{status: "ok"})
  end

  get "/api/v1/inventory" do
    send_json(conn, 200, %{items: FoodtruckBackend.Inventory.snapshot()})
  end

  post "/api/v1/inventory-changes" do
    case FoodtruckBackend.Inventory.report_change(conn.body_params) do
      {:ok, result} ->
        status = if result.duplicate, do: 200, else: 201
        send_json(conn, status, result)

      {:error, reason} ->
        send_json(conn, 400, %{error: Atom.to_string(reason)})
    end
  end

  match _ do
    send_json(conn, 404, %{error: "not_found"})
  end

  defp send_json(conn, status, body) do
    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(body))
  end
end
