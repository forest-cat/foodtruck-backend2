defmodule FoodtruckBackend.Application do
  use Application

  @impl true
  def start(_type, _args) do
    children = [
      FoodtruckBackend.Inventory,
      {Plug.Cowboy,
       scheme: :http,
       plug: FoodtruckBackendWeb.Router,
       options: [port: port(), protocol_options: [idle_timeout: 60_000]]}
    ]

    Supervisor.start_link(children, strategy: :one_for_one, name: FoodtruckBackend.Supervisor)
  end

  defp port do
    case Integer.parse(System.get_env("PORT", "8080")) do
      {port, ""} when port in 1..65_535 -> port
      _ -> raise ArgumentError, "PORT must be an integer between 1 and 65535"
    end
  end
end
