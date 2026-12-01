# Technische Entscheidungen und Architektur

## Geltungsbereich und Vorrang

Dieser ausführbare Prototyp setzt den fachlichen Backend-Entwurf (`Backendentwurf.md`) um. Dessen Annahme, dass PoS-Geräte keine Offline-Fähigkeit benötigen, hat Vorrang vor abweichenden Aussagen im Arc42-Entwurf. Das PoS sendet Bestandsänderungen online an das Backend; Wiederholungen mit derselben `messageId` sind zulässig und werden idempotent behandelt. Der Prototyp konzentriert sich auf UC-B1/UC-B2 (Bestandsänderung und Transportauftrag); Promotions, Abrechnung und Social Media sind als spätere eigenständige Team-/Servicegrenzen vorgesehen, aber nicht Teil der Live-Demo.

## Vorgehensmodell und Zuschnitt

Gewählt ist ein Service-/Use-Case-basierter Entwurf mit fachlichen Grenzen nach DDD-Denkweise. Für den kleinen Demonstrator ist ein modularer Elixir-OTP-Monolith die einfachste lauffähige Verteilung: Bestand und Nachschub laufen als getrennte Module/Verantwortlichkeiten in einem Release, ohne verteilte Transaktionen und Infrastrukturaufwand mehrerer Deployments. Die Modulgrenzen können bei eigenständigem Skalierungs- oder Team-Bedarf zu Diensten extrahiert werden.

| Bereich | Verantwortung / Teamgrenze | Status |
|---|---|---|
| Bestand und Nachschub | Bestandsänderungen, Mindestbestand, Transportauftrag; Team Logistik | Implementiert |
| Promotions | Aktionen, Bundles, Happy Hour; Team Marketing | Fachlich vorgesehen |
| Verkauf und Abrechnung | Tagesabschluss und Buchhaltungsexport; Team Finanzen | Fachlich vorgesehen |
| Tracking und Social Media | Standort- und Aktionsveröffentlichung; Team Kommunikation | Fachlich vorgesehen |

Ein Team von 5±2 Personen kann einen dieser Bereiche von Anforderungen bis Betrieb verantworten. Die Teamgrenzen entsprechen den fachlichen Änderungen und vermeiden, dass ein Marketing-Deployment die Bestandsverarbeitung verändern muss.

## Entscheidungen

### Elixir/OTP und modularer Monolith

**Entscheidung:** Elixir mit OTP-Supervision, Plug/Cowboy als HTTP-Einstieg und einem `GenServer` als serialisiertem Schreiber des lokalen Bestandsjournals. Die Bestandsschreibvorgänge laufen dadurch geordnet; Prozessabstürze werden vom Supervisor behandelt. Die Projektstruktur trennt HTTP, Bestand und Tourenadapter.

**Alternativen:** Verteilte Microservices und ein Broker zwischen jedem fachlichen Dienst. Für ca. 40 Trucks, rund 12.000 Verkäufe am Tag und geschätzte 5–10 Änderungen/Sekunde in der Spitze überwiegt im Prototyp der Betriebsaufwand; die fachlichen Grenzen bleiben trotzdem explizit.

### Persistenz und Idempotenz

**Entscheidung:** DETS persistiert Bestände und verarbeitete Event-IDs auf dem Server. Nach einer Bestandsänderung wird synchronisiert, bevor die API Erfolg meldet. Doppelte `messageId` liefern das frühere Ergebnis, ohne Bestände ein zweites Mal zu ändern.

**Trade-off:** DETS ist für Demo und einen einzelnen Backend-Prozess geeignet, aber kein Ersatz für replizierte relationale Datenbank, Backup- und Hochverfügbarkeitskonzept. In Produktion sollte Bestand und Idempotenz in einer transaktionalen Datenbank mit eindeutiger Event-ID gespeichert werden.

### Bestandsmeldung über REST statt MQTT im MVP

**Entscheidung:** Die bereitgestellte OpenAPI-Schnittstelle wird als REST-API umgesetzt. Der Auftrag setzt zeitnahe Online-Meldung voraus und verlangt keine POS-Offline-Funktion. REST, Idempotenz und Client-Retries decken diese fachliche Annahme ohne Broker-Betrieb ab.

**Abweichung zum Arc42:** MQTT und Offline-Queue aus dem übergeordneten Entwurf sind für diese Aufgabenvariante nicht notwendig. Bei wachsender Zahl von Clients oder asynchronem Betriebsmodell kann ein MQTT-/Broker-Adapter ergänzt werden, ohne die fachliche Bestandsregel zu ändern.

### Tourenplanung: MultiRoute Tour mit Adapter

**Alternativen:** (A) MultiRoute Tour als spezialisiertes System, (B) eigener Dispatch-Dienst mit Stub/Adapter, (C) Tourenlogik im eigenen Backend. C erfüllt die Vorgabe eines vorhandenen Tourenplanungssystems nicht; B ist gut für eine Demo, bietet allein aber keine echte Tourenoptimierung. Daher ist A das Zielsystem; der Port `TransportOrders.create/1` entkoppelt den Bestand von dessen API.

**Demo-Modus:** Ohne `MULTIROUTE_API_URL` antwortet ein lokaler Stub mit einer Demo-Tour-ID, damit die Anwendung ohne Lizenz oder Zugangsdaten live vorführbar ist. Mit gesetzter URL wird `POST {MULTIROUTE_API_URL}/transport-orders` im JSON-Format angesprochen. Dieser generische Adaptervertrag ist ein Integrations-Platzhalter und wurde nicht gegen eine konkrete MultiRoute-Tour-API verifiziert; API-Pfad, Authentisierung, Feldmapping und Fehlersemantik müssen nach Erhalt der Anbieterunterlagen angepasst werden. Keine echten Zugangsdaten in Quellcode oder Demo eintragen.

### Schwellenwerte und Auslösung

**Entscheidung:** Ein Artikel löst Nachschub aus, wenn der neue Bestand strikt unter seinem Mindestbestand liegt. Die Bestellmenge entspricht zunächst `Mindestbestand - aktueller Bestand`. Für die Demo ist ein Truck und ein kleiner Stammdatensatz vorbelegt. Echtbetrieb benötigt administrierbare Artikel-/Truck-Stammdaten, Lieferzeiten, Sicherheitsbestände und eine Tour-Bündelungsfrist; diese sind noch offene Domänenentscheidungen.

Die interaktive Shell-Funktion `FoodtruckBackend.Inventory.set_minimum/3` aktualisiert und synchronisiert einen Mindestbestand in DETS. Eine Änderung, die einen Artikel unter den neuen Grenzwert setzt, wird im Dashboard als kritisch markiert; der Transportauftrag entsteht beim nächsten Bestandsereignis. Die Demo bietet noch keine separate Stammdaten-HTTP-API.

## Umfang, Last und Betriebsqualität

- **Mengengerüst:** Annahme 40 Trucks × ca. 300 Verkäufe/Tag = 12.000 Änderungen/Tag; ca. 5–10 Ereignisse/Sekunde zur Mittagsspitze. Die Demo ist nicht für diese Last oder mehrere Backend-Knoten getestet.
- **Spitzen:** Mittag (11:30–14:00), Happy Hour und Social-Media-Effekte; Batch-/Tourenplanung kann zeitlich gebündelt werden.
- **Verfügbarkeit:** Ziel laut Fachentwurf 99 % außerhalb der Spitze. Die Demo ist ein einzelner Prozess ohne Hochverfügbarkeit; sie zeigt Verhalten, kein Produktions-SLA.
- **Fehlerfreiheit:** Fehlermeldungen werden validiert; Bestandsänderungen sind idempotent und journalisiert. Produktionsbetrieb benötigt DB-Transaktionen, Audit-Trail, Alarmierung und Wiederholungs-/Dead-letter-Prozess für nicht erreichbare Touren-API.
- **Transportdienst-Ausfall:** Die Bestandserfassung bleibt fachlich gültig. Der Prototyp markiert den Transportauftrag als `pending` und wiederholt den Aufruf, wenn dieselbe Event-ID erneut ankommt. Eine zeitgesteuerte Outbox und automatische Wiederholung ohne neuen Client-Aufruf sind noch nicht umgesetzt.
- **Sicherheit:** Demo-HTTP ist nicht für öffentliches Deployment gedacht. Produktion benötigt TLS-Terminierung, Authentisierung/Autorisierung pro Truck, Rate Limits, Datenschutzprüfung, Geheimnisverwaltung und Auditierung.
- **TSE/Zahlung:** Kassensystem, Zahlung, Fiskalisierung und TSE sind keine Bestandteile dieses Backend-Prototyps. Das PoS muss den erfolgreichen Verkauf/TSE-Schritt vor dem Senden der Bestandsänderung durchführen.

## Live-Demo

Voraussetzungen: Elixir 1.16+ und Erlang/OTP, Internetzugang für Mix-Abhängigkeiten.

```sh
mix deps.get
mix test
mix run --no-halt
```

Die Weboberfläche unter `/` fragt `GET /api/v1/dashboard` ab. Trucks werden aus tatsächlich gemeldeten Beständen abgeleitet; `GET /api/v1/trucks`, `/api/v1/transport-orders` und `/api/v1/actions` stellen die gleichen Verantwortungsbereiche separat bereit. Die Aktivitätshistorie unterscheidet Bestandsmeldungen von Nachbestell-/Tourenaufträgen. Im Demo-Modus erscheint der Provider `demo-stub`; `MULTIROUTE_API_URL` aktiviert den beschriebenen externen Adapter.

In einem zweiten Terminal:

```sh
curl -s http://localhost:8080/health
curl -s http://localhost:8080/api/v1/inventory
curl -i -X POST http://localhost:8080/api/v1/inventory-changes \
  -H 'content-type: application/json' \
  -d '{"messageId":"demo-sale-001","truckId":"TRUCK-01","timestamp":"2026-06-06T12:30:00Z","items":[{"articleId":"ART-BURGER-01","quantityChange":-5}]}'
```

Die Demo startet mit 8 Burgern und Mindestbestand 5; die Meldung reduziert den Bestand auf 3 und erzeugt eine Antwort mit Demo-Tour. Wiederholung desselben `messageId` gibt HTTP 200 zurück und verändert Bestand nicht erneut. Daten liegen unter `data/inventory.dets`; für einen frischen Lauf `DATA_DIR=/tmp/foodtruck-demo mix run --no-halt` verwenden.

## Offene Punkte

1. Offizielle MultiRoute-Tour-Schnittstellendokumentation, Authentisierung und Testzugang beschaffen und Adaptervertrag verifizieren.
2. Mindestbestände, Lieferzeiten, Sicherheitsbestand und Regeln zur Tour-Bündelung mit Logistik abstimmen.
3. Betriebsziel 99 % konkretisieren; Datenbank, Backups, Monitoring, Alarmierung, Retry-Outbox und Wiederherstellung testen.
4. OpenAPI um Authentisierung und vollständige Antwort-/Fehler-Schemas ergänzen; HTTPS-Betrieb und Rollenmodell festlegen.
