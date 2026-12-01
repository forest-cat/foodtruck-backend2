defmodule FoodtruckBackendWeb.Router do
  use Plug.Router

  plug Plug.RequestId
  plug Plug.Parsers,
    parsers: [:json],
    pass: ["application/json"],
    json_decoder: Jason

  plug :match
  plug :dispatch

  get "/" do
    conn
    |> put_resp_content_type("text/html")
    |> send_resp(200, index_html())
  end

  get "/health" do
    send_json(conn, 200, %{status: "ok"})
  end

  get "/api/v1/inventory" do
    send_json(conn, 200, %{items: FoodtruckBackend.Inventory.snapshot()})
  end

  get "/api/v1/dashboard" do
    send_json(conn, 200, FoodtruckBackend.Inventory.dashboard())
  end

  get "/api/v1/trucks" do
    send_json(conn, 200, %{items: FoodtruckBackend.Inventory.dashboard().trucks})
  end

  get "/api/v1/transport-orders" do
    send_json(conn, 200, %{items: FoodtruckBackend.Inventory.dashboard().transportOrders})
  end

  get "/api/v1/actions" do
    send_json(conn, 200, %{items: FoodtruckBackend.Inventory.dashboard().actions})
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

  @index_html ~S"""
  <!doctype html>
  <html lang="de">
    <head>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <title>Food Truck – Logistik-Cockpit</title>
      <style>
        :root { color-scheme: light; font-family: Inter, ui-sans-serif, system-ui, sans-serif; color: #17212b; background: #f3f6f4; }
        * { box-sizing: border-box; }
        body { margin: 0; }
        header { padding: 1.5rem clamp(1rem, 4vw, 3rem); color: white; background: #12392e; display: flex; justify-content: space-between; align-items: center; gap: 1rem; }
        header h1 { margin: 0; font-size: 1.5rem; }
        header p { margin: .4rem 0 0; color: #c6ded2; }
        main { max-width: 1440px; margin: auto; padding: 1.5rem clamp(1rem, 4vw, 3rem) 3rem; }
        button, select, input { font: inherit; }
        button { padding: .65rem .9rem; border: 0; border-radius: .45rem; color: white; background: #16704f; cursor: pointer; }
        button:hover { background: #10583e; }
        .status-online { color: #b7f5cf; }
        .status-error { color: #ffb5a8; }
        .muted { color: #66756d; }
        .stats { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 1rem; margin-bottom: 1rem; }
        .stat, .panel { background: white; border: 1px solid #dce5df; border-radius: .7rem; box-shadow: 0 2px 6px #18372a0d; }
        .stat { padding: 1.1rem; }
        .stat strong { display: block; margin-top: .4rem; font-size: 1.8rem; }
        .columns { display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, 1fr); gap: 1rem; align-items: start; }
        .panel { padding: 1.1rem; margin-bottom: 1rem; }
        .panel h2 { margin: 0; font-size: 1.15rem; }
        .panel-head { display: flex; justify-content: space-between; align-items: center; gap: .75rem; margin-bottom: 1rem; }
        .card-list { display: grid; gap: .7rem; }
        .card { padding: .85rem; border: 1px solid #e0e8e3; border-radius: .55rem; }
        .card-top { display: flex; justify-content: space-between; align-items: center; gap: .75rem; }
        .card h3 { margin: 0; font-size: 1rem; }
        .card p { margin: .5rem 0; }
        .inventory-items { display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: .4rem; padding: 0; list-style: none; }
        .inventory-items li { padding: .5rem; border-radius: .4rem; background: #f3f6f4; font-size: .9rem; }
        .low { color: #a93625; background: #fff0ec !important; }
        .badge { display: inline-block; padding: .2rem .5rem; border-radius: 999px; background: #e8eee9; font-size: .78rem; white-space: nowrap; }
        .badge.warning { color: #8b321f; background: #ffebe5; }
        .badge.success { color: #14573b; background: #e1f4e8; }
        .activity { display: grid; gap: .6rem; }
        .activity-row { padding: .8rem; border-left: 3px solid #16704f; background: #f7f9f7; border-radius: .25rem; }
        .activity-row p { margin: .45rem 0 0; }
        .activity-meta { display: flex; justify-content: space-between; gap: .5rem; flex-wrap: wrap; font-size: .85rem; }
        form { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: .65rem; }
        label { display: grid; gap: .3rem; font-size: .9rem; }
        input, select { width: 100%; padding: .6rem; border: 1px solid #ccd8d0; border-radius: .4rem; background: white; }
        form button { grid-column: 1 / -1; }
        .empty { color: #66756d; padding: .75rem 0; }
        .api-note { font-size: .85rem; }
        @media (max-width: 850px) { .stats { grid-template-columns: repeat(2, minmax(0, 1fr)); } .columns { grid-template-columns: 1fr; } }
        @media (max-width: 480px) { header { align-items: flex-start; flex-direction: column; } .stats { gap: .5rem; } .stat { padding: .75rem; } }
      </style>
    </head>
    <body>
      <header>
        <div>
          <h1>Logistik-Cockpit</h1>
          <p>Food-Truck-Bestand, Nachschub und Tourenplanung</p>
        </div>
        <div>
          <span id="connection" class="status-online">● Verbinde …</span>
          <button id="refresh" type="button">Aktualisieren</button>
        </div>
      </header>
      <main>
        <section class="stats" aria-label="Backend-Kennzahlen">
          <div class="stat">Erfasste Trucks<strong id="truck-count">–</strong></div>
          <div class="stat">Unter Mindestbestand<strong id="low-stock-count">–</strong></div>
          <div class="stat">Transportaufträge / Touren<strong id="order-count">–</strong></div>
          <div class="stat">Backend-Aktionen<strong id="action-count">–</strong></div>
        </section>

        <div class="columns">
          <div>
            <section class="panel">
              <div class="panel-head"><h2>Truck-Übersicht</h2><span class="muted">Bestand und Schwellenwerte</span></div>
              <div id="trucks" class="card-list"><p class="empty">Lade Trucks …</p></div>
            </section>
            <section class="panel">
              <div class="panel-head"><h2>Tourenplanung / Nachbestellungen</h2><span id="tour-subtitle" class="muted"></span></div>
              <div id="tours" class="card-list"><p class="empty">Lade Touren …</p></div>
            </section>
          </div>

          <div>
            <section class="panel">
              <div class="panel-head">
                <h2>Backend-Aktivitäten</h2>
                <select id="category" aria-label="Aktivitäten filtern">
                  <option value="all">Alle Kategorien</option>
                  <option value="inventory">Bestandsmeldungen</option>
                  <option value="replenishment">Nachbestellung / Tour</option>
                </select>
              </div>
              <div id="actions" class="activity"><p class="empty">Lade Aktivitäten …</p></div>
            </section>
            <section class="panel">
              <div class="panel-head"><h2>Demo: Bestandsänderung melden</h2></div>
              <form id="change-form">
                <label>Truck-ID<input id="truck" value="TRUCK-01" required></label>
                <label>Artikel-ID<input id="article" value="ART-BURGER-01" required></label>
                <label>Mengenänderung<input id="quantity" type="number" value="-5" step="1" required></label>
                <button type="submit">Verkauf / Änderung senden</button>
              </form>
              <pre id="result" aria-live="polite" class="api-note"></pre>
              <p class="api-note muted">POS-Anbindung: <code>POST /api/v1/inventory-changes</code>. Bei Unterschreitung des Mindestbestands wird automatisch ein Transportauftrag erzeugt.</p>
            </section>
          </div>
        </div>
      </main>

      <script>
        const result = document.querySelector("#result");
        let dashboard = { trucks: [], transportOrders: [], actions: [] };

        function node(tag, className, value) {
          const element = document.createElement(tag);
          if (className) element.className = className;
          if (value !== undefined) element.textContent = value;
          return element;
        }

        function renderTrucks(trucks) {
          const root = document.querySelector("#trucks");
          root.replaceChildren();
          if (trucks.length === 0) {
            root.append(node("p", "empty", "Noch keine Trucks gemeldet."));
            return;
          }
          for (const truck of trucks) {
            const card = node("article", "card");
            const heading = node("div", "card-top");
            heading.append(node("h3", "", truck.truckId));
            heading.append(node("span", `badge ${truck.lowStockCount ? "warning" : "success"}`,
              truck.lowStockCount ? `${truck.lowStockCount} kritisch` : "Bestand OK"));
            card.append(heading);
            card.append(node("p", "muted", truck.lastReportedAt
              ? `Letzte POS-Meldung: ${new Date(truck.lastReportedAt).toLocaleString()}`
              : "Noch keine POS-Meldung empfangen"));
            const items = node("ul", "inventory-items");
            for (const item of truck.items) {
              const below = item.minimum !== null && item.minimum !== undefined && item.quantity < item.minimum;
              items.append(node("li", below ? "low" : "",
                `${item.articleId}: ${item.quantity} / Minimum ${item.minimum ?? "–"}`));
            }
            card.append(items);
            root.append(card);
          }
        }

        function renderTours(orders) {
          const root = document.querySelector("#tours");
          root.replaceChildren();
          document.querySelector("#tour-subtitle").textContent = `${orders.length} Aufträge`;
          if (orders.length === 0) {
            root.append(node("p", "empty", "Noch keine Nachbestellung ausgelöst. Sinkt ein Artikel unter sein Minimum, erscheint hier ein Auftrag."));
            return;
          }
          for (const order of orders) {
            const card = node("article", "card");
            const heading = node("div", "card-top");
            heading.append(node("h3", "", order.tourId || order.reference));
            heading.append(node("span", `badge ${order.status === "accepted" ? "success" : "warning"}`, order.status));
            card.append(heading);
            card.append(node("p", "muted", `${order.truckId} · ${order.provider} · ${new Date(order.createdAt).toLocaleString()}`));
            const lines = node("ul", "inventory-items");
            for (const item of order.items) {
              lines.append(node("li", "", `${item.articleId}: ${item.quantity} nachliefern (Bestand ${item.stockAfterChange}, Minimum ${item.minimum})`));
            }
            card.append(lines);
            if (order.error) card.append(node("p", "low", order.error));
            root.append(card);
          }
        }

        function renderActions(actions) {
          const root = document.querySelector("#actions");
          const category = document.querySelector("#category").value;
          const filtered = category === "all" ? actions : actions.filter(action => action.category === category);
          root.replaceChildren();
          if (filtered.length === 0) {
            root.append(node("p", "empty", "Keine Aktionen in dieser Kategorie."));
            return;
          }
          for (const action of filtered) {
            const row = node("article", "activity-row");
            const meta = node("div", "activity-meta");
            meta.append(node("span", "badge", action.categoryLabel));
            meta.append(node("span", "muted", `${action.truckId} · ${new Date(action.timestamp).toLocaleString()}`));
            row.append(meta);
            row.append(node("p", "", action.summary));
            for (const item of action.items) {
              const detail = action.category === "inventory"
                ? `${item.articleId}: ${item.previousQuantity} → ${item.quantity} (Δ ${item.quantityChange})`
                : `${item.articleId}: ${item.quantity} nachliefern`;
              row.append(node("p", "muted", detail));
            }
            root.append(row);
          }
        }

        function renderDashboard(data) {
          dashboard = data;
          const critical = data.trucks.reduce((count, truck) => count + truck.lowStockCount, 0);
          document.querySelector("#truck-count").textContent = data.trucks.length;
          document.querySelector("#low-stock-count").textContent = critical;
          document.querySelector("#order-count").textContent = data.transportOrders.length;
          document.querySelector("#action-count").textContent = data.actions.length;
          document.querySelector("#connection").textContent = "● Backend verbunden";
          document.querySelector("#connection").className = "status-online";
          renderTrucks(data.trucks);
          renderTours(data.transportOrders);
          renderActions(data.actions);
        }

        async function refreshDashboard() {
          const connection = document.querySelector("#connection");
          try {
            const response = await fetch("/api/v1/dashboard");
            if (!response.ok) throw new Error(`Dashboard konnte nicht geladen werden (HTTP ${response.status})`);
            renderDashboard(await response.json());
          } catch (error) {
            connection.textContent = `● Backend nicht erreichbar: ${error.message}`;
            connection.className = "status-error";
          }
        }

        document.querySelector("#refresh").addEventListener("click", refreshDashboard);
        document.querySelector("#category").addEventListener("change", () => renderActions(dashboard.actions));

        document.querySelector("#change-form").addEventListener("submit", async event => {
          event.preventDefault();
          result.textContent = "Sende Bestandsänderung ...";
          const payload = {
            messageId: crypto.randomUUID(),
            truckId: document.querySelector("#truck").value,
            timestamp: new Date().toISOString(),
            items: [{
              articleId: document.querySelector("#article").value,
              quantityChange: Number(document.querySelector("#quantity").value)
            }]
          };
          try {
            const response = await fetch("/api/v1/inventory-changes", {
              method: "POST",
              headers: { "content-type": "application/json" },
              body: JSON.stringify(payload)
            });
            const body = await response.json();
            result.textContent = JSON.stringify(body, null, 2);
            if (!response.ok) throw new Error(`Meldung fehlgeschlagen (HTTP ${response.status})`);
            await refreshDashboard();
          } catch (error) {
            result.textContent += `\n${error.message}`;
          }
        });

        refreshDashboard();
        window.setInterval(refreshDashboard, 10000);
      </script>
    </body>
  </html>
  """

  defp index_html, do: @index_html
end
