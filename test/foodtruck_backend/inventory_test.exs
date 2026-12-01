defmodule FoodtruckBackend.InventoryTest do
  use ExUnit.Case, async: false
  use Plug.Test
  import Plug.Conn

  alias FoodtruckBackendWeb.Router

  test "serves the live demo page at the root path" do
    conn = conn(:get, "/") |> Router.call(Router.init([]))

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]
    assert conn.resp_body =~ "Logistik-Cockpit"
  end

  test "accepts a sale and creates a transport order below minimum stock" do
    [burger] =
      Enum.filter(FoodtruckBackend.Inventory.snapshot(), fn item ->
        item.truckId == "TRUCK-01" and item.articleId == "ART-BURGER-01"
      end)

    conn =
      conn(:post, "/api/v1/inventory-changes", Jason.encode!(%{
        "messageId" => "event-#{System.unique_integer([:positive])}",
        "truckId" => "TRUCK-01",
        "timestamp" => "2026-06-06T12:30:00Z",
        "items" => [
          %{
            "articleId" => "ART-BURGER-01",
            "quantityChange" => min(-1, burger.minimum - burger.quantity - 1)
          }
        ]
      }))
      |> put_req_header("content-type", "application/json")
      |> Router.call(Router.init([]))

    assert conn.status == 201
    body = Jason.decode!(conn.resp_body)
    assert hd(body["inventory"])["quantity"] < burger.minimum
    assert body["transportOrder"]["status"] == "accepted"
    assert body["transportOrder"]["provider"] == "demo-stub"

    dashboard_conn = conn(:get, "/api/v1/dashboard") |> Router.call(Router.init([]))
    dashboard = Jason.decode!(dashboard_conn.resp_body)

    assert Enum.any?(dashboard["trucks"], &(&1["truckId"] == "TRUCK-01"))
    assert Enum.any?(dashboard["transportOrders"], &(&1["messageId"] == body["messageId"]))
    assert Enum.any?(dashboard["actions"], fn action ->
             action["messageId"] == body["messageId"] and action["category"] == "replenishment"
           end)

    orders_conn = conn(:get, "/api/v1/transport-orders") |> Router.call(Router.init([]))
    orders = Jason.decode!(orders_conn.resp_body)["items"]
    assert Enum.any?(orders, &(&1["messageId"] == body["messageId"]))

    actions_conn = conn(:get, "/api/v1/actions") |> Router.call(Router.init([]))
    actions = Jason.decode!(actions_conn.resp_body)["items"]
    assert Enum.any?(actions, &(&1["messageId"] == body["messageId"]))
  end

  test "retries with the same message id are idempotent" do
    payload = %{
      "messageId" => "duplicate-event-#{System.unique_integer([:positive])}",
      "truckId" => "TRUCK-01",
      "timestamp" => "2026-06-06T12:30:00Z",
      "items" => [%{"articleId" => "ART-DRINK-02", "quantityChange" => -1}]
    }

    assert {:ok, first} = FoodtruckBackend.Inventory.report_change(payload)
    assert {:ok, second} = FoodtruckBackend.Inventory.report_change(payload)
    assert first.inventory == second.inventory
    assert second.duplicate
  end

  test "sets and persists a truck article minimum" do
    truck_id = "TEST-TRUCK-#{System.unique_integer([:positive])}"
    article_id = "TEST-ARTICLE"
    minimum_key = {:minimum, truck_id, article_id}
    stock_key = {:stock, truck_id, article_id}

    :ok = :dets.insert(:foodtruck_inventory, {stock_key, 3})
    on_exit(fn ->
      :dets.delete(:foodtruck_inventory, minimum_key)
      :dets.delete(:foodtruck_inventory, stock_key)
      :dets.sync(:foodtruck_inventory)
    end)

    assert {:ok, %{minimum: 9}} =
             FoodtruckBackend.Inventory.set_minimum(truck_id, article_id, 9)

    updated =
      Enum.find(FoodtruckBackend.Inventory.snapshot(), fn item ->
        item.truckId == truck_id and item.articleId == article_id
      end)

    assert updated.minimum == 9
    assert :dets.lookup(:foodtruck_inventory, minimum_key) == [{minimum_key, 9}]

    truck = Enum.find(FoodtruckBackend.Inventory.dashboard().trucks, &(&1.truckId == truck_id))
    assert truck.status == "needs_restock"
  end

  test "rejects an invalid minimum" do
    assert {:error, :invalid_minimum} =
             FoodtruckBackend.Inventory.set_minimum("TRUCK-01", "ART-BURGER-01", -1)
  end

  test "rejects malformed inventory changes without changing stock" do
    before = FoodtruckBackend.Inventory.snapshot()

    payload = %{
      "truckId" => "TRUCK-01",
      "timestamp" => "not-a-timestamp",
      "items" => [%{"articleId" => "ART-BURGER-01", "quantityChange" => -1}]
    }

    assert {:error, :invalid_timestamp} = FoodtruckBackend.Inventory.report_change(payload)
    assert FoodtruckBackend.Inventory.snapshot() == before
  end
end
