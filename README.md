# Food Truck Backend

Elixir-Backend-Demo für Bestandsänderungsmeldungen und automatisierte Nachschubanforderungen. Das PoS meldet online; Wiederholungen mit `messageId` werden idempotent verarbeitet. Bei Unterschreiten eines Mindestbestands wird ein Transportauftrag über den MultiRoute-Tour-Adapterport angefordert. Ohne Anbieterzugang läuft ein lokaler Tourenstub.

**Voraussetzungen:** Elixir 1.16+ / Erlang OTP.

```sh
mix deps.get
mix test
mix run --no-halt
```

Danach die Live-Demo unter [http://localhost:8080/](http://localhost:8080/) öffnen. Das Logistik-Cockpit zeigt alle gemeldeten Trucks samt Mindestbestand, ausgelöste Transportaufträge/Touren sowie die kategorisierte Aktivitätshistorie. Es aktualisiert sich alle 10 Sekunden und bietet ein Formular zum Senden einer Bestandsänderung. Alternativ sind die API-Endpunkte im zweiten Terminal nutzbar:

```sh
curl -s http://localhost:8080/health
curl -s http://localhost:8080/api/v1/inventory
curl -s http://localhost:8080/api/v1/dashboard
curl -s http://localhost:8080/api/v1/trucks
curl -s http://localhost:8080/api/v1/transport-orders
curl -s http://localhost:8080/api/v1/actions
curl -i -X POST http://localhost:8080/api/v1/inventory-changes \
  -H 'content-type: application/json' \
  -d '{"messageId":"demo-sale-001","truckId":"TRUCK-01","timestamp":"2026-06-06T12:30:00Z","items":[{"articleId":"ART-BURGER-01","quantityChange":-5}]}'
```

Die Demo startet standardmäßig mit 8 Burgern (Mindestbestand 5). Das Formular sendet standardmäßig `-5`, setzt den Bestand dadurch auf 3 und erzeugt sichtbar einen Nachbestellauftrag mit Demo-Tour. Wiederholung desselben `messageId` ändert den Bestand nicht erneut. Daten liegen unter `data/inventory.dets`; für einen frischen Bestand `DATA_DIR=/tmp/foodtruck-demo mix run --no-halt` verwenden.

Mindestbestand im interaktiven Elixir-Shell anpassen:

```elixir
FoodtruckBackend.Inventory.set_minimum("TRUCK-02", "ART-BURGER-01", 3)
FoodtruckBackend.Inventory.set_minimum("TRUCK-03", "ART-BURGER-01", 2)
FoodtruckBackend.Inventory.dashboard().trucks
```

Der neue Mindestbestand wird sofort gespeichert und im Dashboard angezeigt. Wird er über den aktuellen Bestand gesetzt, erscheint der Truck als `needs_restock`; ein Transportauftrag wird beim nächsten Bestandsereignis ausgelöst.

API-Definition: [`openapi.yaml`](openapi.yaml). Architekturentscheidungen, Annahmen, Demoablauf und offene Produktionslücken: [`ARCHITECTURE.md`](ARCHITECTURE.md).
