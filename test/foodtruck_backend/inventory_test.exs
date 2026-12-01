defmodule FoodtruckBackend.InventoryTest do
  use ExUnit.Case, async: false
  use Plug.Test
  import Plug.Conn

  alias FoodtruckBackendWeb.Router

  test "serves the live demo page at the root path" do
    conn = conn(:get, "/") |> Router.call(Router.init([]))

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]
    assert conn.resp_body =~ "Food Truck – Bestandsdemo"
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
