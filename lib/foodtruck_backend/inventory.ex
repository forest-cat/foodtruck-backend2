defmodule FoodtruckBackend.Inventory do
  @moduledoc """
  Serializes inventory changes and stores stock plus processed message IDs in DETS.
  The truck sends online; `messageId` makes transport retries safe from double booking.
  """

  use GenServer

  @table :foodtruck_inventory

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def report_change(payload), do: GenServer.call(__MODULE__, {:report_change, payload}, 15_000)
  def snapshot, do: GenServer.call(__MODULE__, :snapshot)
  def dashboard, do: GenServer.call(__MODULE__, :dashboard)
  def set_minimum(truck_id, article_id, minimum),
    do: GenServer.call(__MODULE__, {:set_minimum, truck_id, article_id, minimum})

  @impl true
  def init(opts) do
    data_dir = Keyword.get(opts, :data_dir, System.get_env("DATA_DIR", "data"))
    File.mkdir_p!(data_dir)
    path = Path.join(data_dir, "inventory.dets") |> String.to_charlist()

    case :dets.open_file(@table, file: path, type: :set, repair: true) do
      {:ok, @table} ->
        seed_demo_data()
        :ok = :dets.sync(@table)
        {:ok, %{table: @table}}

      {:error, reason} ->
        {:stop, {:dets_open_failed, reason}}
    end
  end

  @impl true
  def handle_call({:report_change, payload}, _from, state) do
    with {:ok, event} <- normalize_event(payload),
         {:ok, result} <- apply_event(state.table, event) do
      {:reply, {:ok, result}, state}
    else
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call(:snapshot, _from, state) do
    {:reply, inventory_snapshot(state.table), state}
  end

  def handle_call({:set_minimum, truck_id, article_id, minimum}, _from, state)
      when is_binary(truck_id) and truck_id != "" and is_binary(article_id) and article_id != "" and
             is_integer(minimum) and minimum >= 0 do
    key = {:minimum, truck_id, article_id}
    :ok = :dets.insert(state.table, {key, minimum})
    :ok = :dets.sync(state.table)

    {:reply, {:ok, %{truckId: truck_id, articleId: article_id, minimum: minimum}}, state}
  end

  def handle_call({:set_minimum, _truck_id, _article_id, _minimum}, _from, state) do
    {:reply, {:error, :invalid_minimum}, state}
  end

  def handle_call(:dashboard, _from, state) do
    stocks = inventory_snapshot(state.table)

    events =
      :dets.foldl(
        fn
          {{:processed, _message_id}, event}, acc -> [event | acc]
          _, acc -> acc
        end,
        [],
        state.table
      )
      |> Enum.sort_by(& &1.timestamp, :desc)

    trucks = build_trucks(stocks, events)
    transport_orders = build_transport_orders(events)
    actions = build_actions(events, transport_orders)

    {:reply,
     %{
       trucks: trucks,
       inventory: stocks,
       transportOrders: transport_orders,
       actions: actions,
       generatedAt: DateTime.utc_now() |> DateTime.to_iso8601()
     }, state}
  end

  @impl true
  def terminate(_reason, %{table: table}) do
    :dets.sync(table)
    :dets.close(table)
  end

  defp normalize_event(payload) when is_map(payload) do
    truck_id = Map.get(payload, "truckId")
    timestamp = Map.get(payload, "timestamp")
    items = Map.get(payload, "items")

    cond do
      not is_binary(truck_id) or truck_id == "" ->
        {:error, :invalid_truck_id}

      not valid_timestamp?(timestamp) ->
        {:error, :invalid_timestamp}

      not is_nil(Map.get(payload, "messageId")) and
          (not is_binary(Map.get(payload, "messageId")) or Map.get(payload, "messageId") == "") ->
        {:error, :invalid_message_id}

      not is_list(items) or items == [] ->
        {:error, :items_required}

      true ->
        with {:ok, normalized_items} <- normalize_items(items) do
          {:ok,
           %{
             message_id: Map.get(payload, "messageId") || new_message_id(),
             truck_id: truck_id,
             timestamp: timestamp,
             items: normalized_items
           }}
        end
    end
  end

  defp normalize_event(_), do: {:error, :invalid_payload}

  defp normalize_items(items) do
    Enum.reduce_while(items, {:ok, []}, fn item, {:ok, acc} ->
      article_id = Map.get(item, "articleId")
      quantity_change = Map.get(item, "quantityChange")

      if is_binary(article_id) and article_id != "" and is_integer(quantity_change) and
           quantity_change != 0 do
        {:cont, {:ok, [%{article_id: article_id, quantity_change: quantity_change} | acc]}}
      else
        {:halt, {:error, :invalid_item}}
      end
    end)
    |> case do
      {:ok, normalized} -> {:ok, Enum.reverse(normalized)}
      error -> error
    end
  end

  defp valid_timestamp?(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, _datetime, _offset} -> true
      _ -> false
    end
  end

  defp valid_timestamp?(_), do: false

  defp apply_event(table, event) do
    processed_key = {:processed, event.message_id}

    case :dets.lookup(table, processed_key) do
      [{^processed_key, result}] ->
        {:ok, result |> retry_pending_transport_order() |> Map.put(:duplicate, true)}

      [] ->
        apply_new_event(table, event, processed_key)
    end
  end

  defp retry_pending_transport_order(%{transportOrder: %{status: "pending", order: order}} = result) do
    case FoodtruckBackend.TransportOrders.create(order) do
      {:ok, response} ->
        updated = %{result | transportOrder: response}
        :ok = :dets.insert(@table, {{:processed, result.messageId}, updated})
        :ok = :dets.sync(@table)
        updated

      {:error, reason} ->
        %{result | transportOrder: %{result.transportOrder | error: inspect(reason)}}
    end
  end

  defp retry_pending_transport_order(result), do: result

  defp apply_new_event(table, event, processed_key) do
    new_stocks =
      Enum.map(event.items, fn item ->
        key = {:stock, event.truck_id, item.article_id}
        current = read_quantity(table, key)
        next = current + item.quantity_change
        :ok = :dets.insert(table, {key, next})

        %{
          articleId: item.article_id,
          previousQuantity: current,
          quantity: next,
          quantityChange: item.quantity_change,
          minimum: read_minimum(table, event.truck_id, item.article_id)
        }
      end)

    shortages =
      Enum.filter(new_stocks, fn stock ->
        is_integer(stock.minimum) and stock.quantity < stock.minimum
      end)

    transport_order =
      case shortages do
        [] ->
          nil

        items ->
          order = %{
            reference: "FOOD-#{event.message_id}",
            truckId: event.truck_id,
            requestedAt: event.timestamp,
            items:
              Enum.map(items, fn item ->
                %{
                  articleId: item.articleId,
                  quantity: item.minimum - item.quantity,
                  stockAfterChange: item.quantity,
                  minimum: item.minimum
                }
              end)
          }

          case FoodtruckBackend.TransportOrders.create(order) do
            {:ok, response} -> response
            {:error, reason} -> %{status: "pending", error: inspect(reason), order: order}
          end
      end

    result = %{
      messageId: event.message_id,
      truckId: event.truck_id,
      timestamp: event.timestamp,
      inventory: new_stocks,
      transportOrder: transport_order,
      duplicate: false
    }

    :ok = :dets.insert(table, {processed_key, result})
    :ok = :dets.sync(table)
    {:ok, result}
  end

  defp read_quantity(table, key) do
    case :dets.lookup(table, key) do
      [{^key, quantity}] -> quantity
      [] -> 0
    end
  end

  defp inventory_snapshot(table) do
    stocks =
      :dets.foldl(
        fn
          {{:stock, truck_id, article_id}, quantity}, acc ->
            [
              %{
                truckId: truck_id,
                articleId: article_id,
                quantity: quantity,
                minimum: read_minimum(table, truck_id, article_id)
              }
              | acc
            ]

          _, acc ->
            acc
        end,
        [],
        table
      )

    Enum.sort_by(stocks, &{&1.truckId, &1.articleId})
  end

  defp build_trucks(stocks, events) do
    stocks
    |> Enum.group_by(& &1.truckId)
    |> Enum.map(fn {truck_id, items} ->
      latest_event = Enum.find(events, &(&1.truckId == truck_id))

      low_stock_count =
        Enum.count(items, fn item ->
          is_integer(item.minimum) and item.quantity < item.minimum
        end)

      %{
        truckId: truck_id,
        status: if(low_stock_count > 0, do: "needs_restock", else: "stock_ok"),
        itemCount: length(items),
        lowStockCount: low_stock_count,
        lastReportedAt: latest_event && latest_event.timestamp,
        items: items
      }
    end)
    |> Enum.sort_by(& &1.truckId)
  end

  defp build_transport_orders(events) do
    Enum.flat_map(events, fn event ->
      case event.transportOrder do
        order when is_map(order) ->
          request = Map.get(order, :order, %{})

          [
            %{
              messageId: event.messageId,
              truckId: event.truckId,
              createdAt: event.timestamp,
              status: Map.get(order, :status, "unknown"),
              provider: Map.get(order, :provider, "multiroute"),
              tourId: Map.get(order, :tourId),
              reference: Map.get(request, :reference, "FOOD-#{event.messageId}"),
              items: Map.get(request, :items, []),
              error: Map.get(order, :error)
            }
          ]

        _ ->
          []
      end
    end)
    |> Enum.sort_by(& &1.createdAt, :desc)
  end

  defp build_actions(events, transport_orders) do
    inventory_actions =
      Enum.map(events, fn event ->
        below_minimum =
          Enum.any?(event.inventory, fn item ->
            is_integer(item.minimum) and item.quantity < item.minimum
          end)

        %{
          id: "inventory-#{event.messageId}",
          category: "inventory",
          categoryLabel: "Bestandsmeldung",
          type: "inventory_change",
          timestamp: event.timestamp,
          truckId: event.truckId,
          messageId: event.messageId,
          status: "processed",
          summary:
            if(below_minimum,
              do: "Bestand aktualisiert – Mindestbestand unterschritten",
              else: "Bestand aktualisiert"
            ),
          items: event.inventory
        }
      end)

    replenishment_actions =
      Enum.map(transport_orders, fn order ->
        %{
          id: "replenishment-#{order.messageId}",
          category: "replenishment",
          categoryLabel: "Nachbestellung / Tour",
          type: "transport_order",
          timestamp: order.createdAt,
          truckId: order.truckId,
          messageId: order.messageId,
          status: order.status,
          summary:
            if(order.tourId,
              do: "Tour #{order.tourId} an #{order.provider} übergeben",
              else: "Transportauftrag #{order.reference} an #{order.provider} übergeben"
            ),
          items: order.items,
          error: order.error
        }
      end)

    (inventory_actions ++ replenishment_actions)
    |> Enum.sort_by(& &1.timestamp, :desc)
  end

  defp read_minimum(table, truck_id, article_id) do
    key = {:minimum, truck_id, article_id}

    case :dets.lookup(table, key) do
      [{^key, quantity}] -> quantity
      [] -> nil
    end
  end

  defp seed_demo_data do
    if System.get_env("DEMO_SEED", "true") == "true" do
      seed_if_missing({:stock, "TRUCK-01", "ART-BURGER-01"}, 8)
      seed_if_missing({:minimum, "TRUCK-01", "ART-BURGER-01"}, 5)
      seed_if_missing({:stock, "TRUCK-01", "ART-DRINK-02"}, 12)
      seed_if_missing({:minimum, "TRUCK-01", "ART-DRINK-02"}, 4)

      seed_if_missing({:stock, "TRUCK-02", "ART-BURGER-01"}, 10)
      seed_if_missing({:minimum, "TRUCK-02", "ART-BURGER-01"}, 8)
      seed_if_missing({:stock, "TRUCK-02", "ART-DRINK-02"}, 12)
      seed_if_missing({:minimum, "TRUCK-02", "ART-DRINK-02"}, 8)

      seed_if_missing({:stock, "TRUCK-03", "ART-BURGER-01"}, 2)
      seed_if_missing({:minimum, "TRUCK-03", "ART-BURGER-01"}, 1)
      seed_if_missing({:stock, "TRUCK-03", "ART-DRINK-02"}, 5)
      seed_if_missing({:minimum, "TRUCK-03", "ART-DRINK-02"}, 4)
    end
  end

  defp seed_if_missing(key, value) do
    if :dets.lookup(@table, key) == [], do: :dets.insert(@table, {key, value})
  end

  defp new_message_id do
    <<a::32, b::16, c::16, d::16, e::48>> = :crypto.strong_rand_bytes(16)
    Enum.join(
      [
        hex(a, 8),
        hex(b, 4),
        hex(c, 4),
        hex(d, 4),
        hex(e, 12)
      ],
      "-"
    )
  end

  defp hex(value, width), do: value |> Integer.to_string(16) |> String.downcase() |> String.pad_leading(width, "0")
end
