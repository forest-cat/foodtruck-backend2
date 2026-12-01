defmodule FoodtruckBackend.TransportOrders do
  @moduledoc """
  Port to the route-planning system. The demo uses a deterministic local stub;
  configure MULTIROUTE_API_URL only after the actual vendor contract is verified.
  """

  def create(order) do
    case System.get_env("MULTIROUTE_API_URL") do
      nil -> {:ok, stub_response(order)}
      "" -> {:ok, stub_response(order)}
      base_url -> post_to_multiroute(base_url, order)
    end
  end

  defp stub_response(order) do
    %{
      status: "accepted",
      provider: "demo-stub",
      tourId: "DEMO-TOUR-#{order.reference}",
      order: order
    }
  end

  defp post_to_multiroute(base_url, order) do
    :inets.start()
    :ssl.start()
    url = String.trim_trailing(base_url, "/") <> "/transport-orders"
    body = Jason.encode!(order)
    headers = [{~c"content-type", ~c"application/json"}]

    case :httpc.request(
           :post,
           {String.to_charlist(url), headers, ~c"application/json", body},
           [timeout: 5_000, connect_timeout: 3_000],
           [body_format: :binary]
         ) do
      {:ok, {{_version, status, _reason}, _headers, response_body}} when status in 200..299 ->
        {:ok,
         %{
           status: "accepted",
           provider: "multiroute",
           response: response_body,
           order: order
         }}

      {:ok, {{_version, status, _reason}, _headers, response_body}} ->
        {:error, {:provider_rejected, status, response_body}}

      {:error, reason} ->
        {:error, {:provider_unavailable, reason}}
    end
  end
end
