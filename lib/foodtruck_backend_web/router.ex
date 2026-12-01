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
      <title>Food Truck – Bestandsdemo</title>
      <style>
        :root { color-scheme: light; font-family: system-ui, sans-serif; }
        body { max-width: 760px; margin: 3rem auto; padding: 0 1rem; color: #17212b; }
        h1 { margin-bottom: .25rem; }
        .muted { color: #586574; }
        form, section { margin-top: 1.5rem; padding: 1rem; border: 1px solid #d5dde5; border-radius: .6rem; }
        label { display: block; margin: .75rem 0 .25rem; font-weight: 600; }
        input, button { box-sizing: border-box; width: 100%; padding: .65rem; font: inherit; }
        button { margin-top: 1rem; border: 0; border-radius: .4rem; background: #146c43; color: white; cursor: pointer; }
        li { margin: .45rem 0; }
        pre { white-space: pre-wrap; overflow-wrap: anywhere; }
      </style>
    </head>
    <body>
      <h1>Food Truck – Bestandsdemo</h1>
      <p class="muted">Bestand live ansehen und eine Bestandsänderung an die Backend-API senden.</p>

      <section>
        <h2>Aktueller Bestand</h2>
        <button id="refresh" type="button">Bestand aktualisieren</button>
        <ul id="inventory"><li>Lade Bestand …</li></ul>
      </section>

      <form id="change-form">
        <h2>Bestandsänderung melden</h2>
        <label for="truck">Truck-ID</label>
        <input id="truck" value="TRUCK-01" required>
        <label for="article">Artikel-ID</label>
        <input id="article" value="ART-BURGER-01" required>
        <label for="quantity">Mengenänderung (Verkauf = negativ)</label>
        <input id="quantity" type="number" value="-1" step="1" required>
        <button type="submit">Änderung senden</button>
      </form>

      <section>
        <h2>Antwort</h2>
        <pre id="result" aria-live="polite">Noch keine Meldung gesendet.</pre>
      </section>

      <script>
        const inventory = document.querySelector("#inventory");
        const result = document.querySelector("#result");

        async function refreshInventory() {
          inventory.replaceChildren();
          const response = await fetch("/api/v1/inventory");
          if (!response.ok) throw new Error(`Bestand konnte nicht geladen werden (HTTP ${response.status})`);
          const data = await response.json();
          if (data.items.length === 0) {
            inventory.innerHTML = "<li>Keine Bestandsdaten vorhanden.</li>";
            return;
          }
          for (const item of data.items) {
            const row = document.createElement("li");
            row.textContent = `${item.truckId} · ${item.articleId}: ${item.quantity} (Minimum ${item.minimum ?? "nicht gesetzt"})`;
            inventory.append(row);
          }
        }

        document.querySelector("#refresh").addEventListener("click", () => {
          refreshInventory().catch(error => { result.textContent = error.message; });
        });

        document.querySelector("#change-form").addEventListener("submit", async event => {
          event.preventDefault();
          result.textContent = "Sende Bestandsänderung …";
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
            await refreshInventory();
          } catch (error) {
            result.textContent += `\n${error.message}`;
          }
        });

        refreshInventory().catch(error => { inventory.textContent = error.message; });
      </script>
    </body>
  </html>
  """

  defp index_html, do: @index_html
end
