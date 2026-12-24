# Token Stats — Spezifikation

macOS-Menüleisten-App, die die Kontingente aller lokal angemeldeten KI-Coding-Abos
anzeigt: Session-Fenster, Wochenlimit, Modell-Limits, Restguthaben — plus eine
Verbrauchsseite mit Tokenzahlen und API-Vergleichswert.

Vorbild sind die Bar-Widgets aus dem Omarchy-Umfeld (claudebar/codexbar, OAgents,
omarchy-ai-usage, ai-usage-bar). Sie sind nicht Teil von Omarchy selbst, folgen aber
alle demselben Muster: ein Icon in der Bar, ein Panel mit einem Abschnitt je Abo.

Visueller Entwurf (Mockups von Menüleiste, Popover, Verbrauchsseite, Einstellungen,
Mitteilung): https://claude.ai/artifact/XYL3hXk3QU1F5wpBQzkd3w

---

## 1. Produktziel

Eine Frage soll ohne Browser, ohne CLI und ohne Nachdenken beantwortet werden:
**„Darf ich noch?“** — und als zweite Frage: **„Was habe ich verbraucht, und was hätte
das ohne Abo gekostet?“**

Nicht-Ziele: kein Kostenmanagement-Dashboard, keine Cloud, kein Konto, keine Telemetrie,
kein Verändern von Zugangsdaten außer beim expliziten Account-Wechsel.

---

## 2. Menüleiste

Standardanzeige ist **nur das Template-Icon** (Roboterkopf), dessen Farbe den Zustand
codiert. Alles Weitere ist Option in den Einstellungen, weil Breite in der Menüleiste
teuer ist.

| Modus | Anzeige | Breite |
|---|---|---|
| `icon` (Standard) | nur Icon, Zustandsfarbe | ~22 pt |
| `icon+pct` | Icon + Prozent des knappsten Limits | ~26–30 pt |
| `icon+bars` | Icon + zwei 3-pt-Mini-Balken (oben Session, unten Woche) | ~30 pt |

- Angezeigter Wert: **knappstes Limit über alle Anbieter** (Standard) oder ein fest
  gewählter Wert (z. B. immer „Claude · Woche“).
- Zustandsfarben: < 50 % grün, 50–79 % neutral/grün, 80–99 % gelb, ≥ 100 % rot.
  (Omarchy-Konvention: gelb ab 80 %, rot ab 100 %.)
- Template-Icon, damit Hell/Dunkel automatisch passt; bei aktivierter Zustandsfarbe
  wird das Icon getönt.
- Optional ein eigenes Symbol pro Client — möglich, aber **nicht** Standard.
- Linksklick öffnet das Popover, Rechtsklick ein `NSMenu`:
  Aktualisieren · Anzeige-Modus · Bei Anmeldung starten · Einstellungen · Beenden.

---

## 3. Popover

Breite 372 pt. Aufbau von oben nach unten:

### 3.1 Kopfzeile
Roboter-Icon · „Token Stats“ · rechts der Seitenumschalter `Limits · Verbrauch` (§3.3).
Das knappste Limit steht hier nicht mehr (Entscheidung 28.09.2026): Es ist schon in der
Menüleiste sichtbar und in den Tab-Punkten; doppelt wirkte der Kopf überladen.

### 3.2 Tab-Leiste — ein Tab je Anbieter
`Antigravity · Claude · Codex · Copilot · +2`

- Jeder Tab trägt einen 5-pt-Statuspunkt in der Zustandsfarbe. Damit ist der kritische
  Anbieter ohne Klick sichtbar.
- **Alphabetisch nach Namen**, beim Öffnen ist der knappste Client aktiv. Ursprünglich
  stand der knappste links – dadurch sprang die Reihenfolge mit jedem Abruf und wirkte
  willkürlich. Dringlichkeit zeigen Statuspunkt und aktiver Tab.
- Passen nicht alle Tabs in die Breite, sammelt `+n` den Rest in einem Menü.
- Tabs statt langer Liste, weil die Popover-Höhe sonst mit jedem Anbieter wächst.
- Mehrere Konten eines Anbieters: Die Anbieter-Tabs bleiben fest, darunter steht auf
  „Limits“ eine umbrechende **Kontoleiste** (§6 „Mehrere Konten je Anbieter“). `+n` gilt nur
  für Anbieter, nie für Konten; Konten verdrängen keinen Anbieter.

### 3.3 Seitenumschalter
`Limits · Verbrauch` als schlanker Kapsel-Umschalter rechts in der Kopfzeile, gilt für
alle Tabs. Kein Segmented Control im Inhalt — das wirkte zu klotzig.
Beim Öffnen steht **immer „Limits“** — die Auswahl wird absichtlich nicht gemerkt.

### 3.4 Seite „Limits“
Kopfzeile des Tabs: Client-Name · Plan (`Max 20×`) · Zustands-Chip mit knappstem Wert.

Je Limit eine Meter-Zeile:

```
Woche  7 d, alle Modelle                      82 %
[██████████████▒▒▒▒░░░░░░░░]   ← Pace-Marke bei 64 %, ▒ = schraffierte Differenz
Reset Mi 09:00                      1 Tag vorgegriffen
```

- Balken 6 pt hoch, Füllfarbe = Zustandsfarbe.
- **Pace-Marke:** dünne senkrechte Marke an der Position „Anteil der verstrichenen
  Fensterzeit“, also dort, wo man bei gleichmäßigem Verbrauch stünde.
- **Differenz als Fläche:** Der Abstand zwischen Füllstand und Marke ist schraffiert —
  kräftig, wenn der Verbrauch der Zeit voraus ist, blass, wenn Kontingent liegen bleibt.
  Unter 3 Prozentpunkten Abstand keine Fläche.
- **Differenz als Zeit:** Der Text rechnet den Abstand in Fensterzeit um: „1 Tag
  vorgegriffen“, „4 Tage ungenutzt“, „54 Min. vorgegriffen“, sonst „im Takt“. Vorher stand
  dort „64 % der Zeit · 18 Pkt. über Plan“; unter Prozentpunkten konnte sich niemand etwas
  vorstellen, und „Plan“ ließ sich mit dem Abo-Plan in der Kopfzeile verwechseln. Eine
  Hochrechnung („leer ab Mo 20 Uhr“) wurde verworfen, weil sie kurz nach dem Reset stark
  schwankt. Entwürfe: https://claude.ai/artifact/5HkPZTH2jxgkE21x1gvLdi
- Reset-Zeit als Uhrzeit bzw. Wochentag + Uhrzeit, nicht als Countdown.
- Zeilen für Claude: Session 5 h (nur, wenn der Server sie liefert) · Woche 7 d · Opus · Sonnet.
- Darunter Pills für Beträge und Kleinwerte: `Extra 12,40 $ / 50 $` (Währung aus der Antwort, z. B. `331,63 € / 500,00 €`), `Guthaben 7,10 $`,
  `heute 4,1 M Tokens`.

### 3.5 Seite „Verbrauch“
- Zeitraum-Umschalter: **Heute · 7 Tage · 30 Tage · Abrechnungsmonat.**
  Der Abrechnungsmonat macht den Vergleich mit dem Abopreis erst ehrlich.
- Zwei Kennzahl-Tiles: `Tokens 38,4 M` (Unterzeile: Cache-Anteil) und
  `API-Vergleichswert 214,80 $` (Unterzeile: `Abo 200 $ / Monat`).
- Tagesdiagramm: eine Säule pro Tag, heutiger Tag hervorgehoben.
- Aufschlüsselung je Modell: `Opus 5 · 2,1 M in · 0,4 M out · 4,2 M Cache → 121,40 $`,
  Summenzeile unten.
- Fußnote, die die Rechnung offenlegt (siehe Abschnitt 6).
- Umgesetzt (v2): Standardzeitraum „7 Tage“; „Heute“ ohne Tagesdiagramm; bei 30 Tagen
  Säulen ohne Beschriftung (Tooltip je Tag). Der Stichtag für „Abrechnungsmonat“ steht in
  den Einstellungen (Standard: 1.; in kürzeren Monaten gilt der Monatsletzte). „Abo x $ /
  Monat“ nur für bekannte Pläne (Claude Pro/Max 5×/Max 20×, Codex Plus/Pro).
  Die Modellzeile zeigt „Cache“ als Summe; die Aufteilung Schreiben/Lesen steht im Tooltip.
- **RTK-Block (Issue #15):** Ist rtk installiert, steht unter der Modell-Liste „RTK · alle
  Clients“ mit gesparten Tokens, Anteil und Zahl der gefilterten Befehle im gewählten
  Zeitraum; ohne Befehle im Zeitraum ein Hinweis, ohne rtk kein Block. rtk hält nicht fest,
  welcher Agent einen Befehl ausgelöst hat, darum steht in Claude und Codex derselbe Block.
  Kein Geldbetrag: Was eine gesparte Ausgabe wert ist, hängt zu stark von Modell und Cache
  ab. Quelle ist `rtk gain --format json --daily`, nicht rtks `history.db` – deren Schema
  ist undokumentiert, und die Rohsummen enthalten Einträge, die `rtk gain` nicht mitzählt.
  Die Tagesgrenzen sind die von rtk. Nicht im CSV-Export und nicht in den Widgets.
- **Cache getrennt ausweisen** ist Pflicht: bei Claude Code sind oft ~80 % des Volumens
  Cache-Reads zu einem Bruchteil des Input-Preises. Eine nackte Gesamt-Tokenzahl führt
  in die Irre.

### 3.6 Fußzeile
- Links: Konto-Button — Avatar (Initiale), Name, „2 Konten“, Chevron. Klick öffnet ein
  Menü mit allen Logins. **Ausgegraut, solange eine Claude-Code-Session läuft.**
- Rechts: Zeitstempel (`vor 1 Min.`), Icon-Button „Aktualisieren“ (Kreispfeil) und
  **beschrifteter Button „⚙ Einstellungen“**.
- Beide Buttons gerahmt mit eigener Fläche (26 pt). Der Einstellungs-Button ist
  beschriftet, weil ein reines 14-pt-Icon in der Fußzeile nicht gefunden wird —
  das war ein konkreter Befund aus dem Entwurf.
- Das Zahnrad-Icon braucht echte Zähne (Ring + 8 Zähne). Ein Kreis mit Strahlen
  (Feather-Stil) liest sich als Sonne.

Einstellungen sind auf drei Wegen erreichbar: Zahnrad-Button, Rechtsklick aufs
Menüleisten-Symbol, `⌘,` bei offenem Popover.

---

## 4. Einstellungen

Eigenes Fenster, Abschnitt **Anzeige**:

- Menüleiste: `Nur Icon` | `Icon + %` | `Icon + Balken`
- Angezeigter Wert: `Knappstes Limit` | `Fester Wert …`
- Checkboxen: Zustandsfarbe im Icon verwenden · Eigenes Symbol pro Client ·
  API-Vergleichswert in Geld anzeigen · Bei Anmeldung starten

Reihenfolge (Designer-Entwurf „Einstellungen aufräumen“, von Sven am 17.12.2026
freigegeben): **Anzeige**, **Daten** (Stichtag des Abos, Abfrageintervall, mindestens
300 s), **iPhone** (iCloud), **Updates** (automatisch suchen an/aus, „Jetzt suchen“,
installierte Version, letzte Suche), dann die Kontenabschnitte **Claude-Konten**,
**Codex-Konten**, **Weitere Anbieter** (§6). Der Kontenblock wächst mit jedem Konto und
steht darum am Ende; die kleinen Abschnitte bleiben ohne Scrollen sichtbar. Geplant:
**Anbieter** (je Client an/aus, Reihenfolge), **Mitteilungen** (Schwellen).

Eine Regel für Texte: Was man zum Bedienen braucht, steht in der Zeile. Hintergrund steht
wörtlich in einem ⓘ-Popover, ein Zustand als Sekundärzeile (`.primary` mit 64 % Deckkraft,
≥ 4,5:1 Kontrast; das System-`.secondary` hat hell nur etwa 3,8:1). Fußnoten gibt es nur
noch bei „Weitere Anbieter“. Anzeige-Optionen sind Checkboxen; „Stand nach iCloud
übertragen“ und „Automatisch nach Updates suchen“ bleiben Schalter, weil dort etwas den Mac
verlässt bzw. installiert wird. Ist ein Schalter nicht verfügbar, werden nur Schalter und
Titel grau, der Grund steht lesbar darunter („Nicht verfügbar: Dieser Build hat keine
iCloud-Berechtigung.“). Fensterbreite 460 pt.

Die Geld-Anzeige ist abschaltbar, weil Tokenzahlen belastbar sind, der Geldbetrag
aber eine Modellrechnung ist.

---

## 5. Mitteilungen

- Schwellen **50 %, 80 %, 90 %** pro Fenster, je Schwelle einmal pro Fenster.
- Zusätzlich „Fenster zurückgesetzt, Kontingent wieder da“.
- Jede Schwelle einzeln abschaltbar.
- Inhalt nennt Rest und Reset, plus die nächstbeste Alternative:
  „Opus-Wochenlimit bei 90 % — Rest ≈ 20 Min. Opus · Reset Mi 09:00. Sonnet liegt bei 54 %.“

---

## 6. Anbieter und Datenquellen

Auf dem Zielrechner bereits vorhanden: `~/.claude`, `~/.codex`, `~/.gemini`,
`~/.copilot`, `~/.cursor`, `~/.antigravity`, `~/.config/opencode`.

| Anbieter | Angezeigte Limits | Quelle | Stufe |
|---|---|---|---|
| **Claude Code** | Session 5 h · Woche 7 d · Opus/Sonnet · Extra-Verbrauch, Guthaben | Schlüsselbund `Claude Code-credentials` (macOS!) bzw. `~/.claude/.credentials.json` → `api.anthropic.com/api/oauth/usage` | v1 |
| **Codex** | Session 5 h · Woche · Code-Review · Credits | `~/.codex/auth.json` → ChatGPT-Usage-Endpunkt | v1 |
| **Antigravity** (Google) | Wochenlimit Gemini, Wochenlimit Claude & GPT; bei AI Pro/Ultra zusätzlich 5-h-Fenster | Schlüsselbund `gemini`/`antigravity` (Antigravity-CLI `agy`) → `daily-cloudcode-pa.googleapis.com/v1internal:retrieveUserQuotaSummary` | v3 ✅ |
| **Ollama Cloud** | Session 5 h · Woche mit Reset oder Monatsguthaben (je nach Plan), Zusatzguthaben, Nutzungsstatistik | `~/.ollama/id_ed25519` signiert → `ollama.com/api/balance`, `/api/usage`, `/api/me` | v3 ✅ |
| **GitHub Copilot** | Premium-Requests/Monat, Chat-Quota | `gh`-Token / `~/.copilot` → Copilot-Usage-API | v3 |
| **Cursor** | Monatskontingent, Usage-based-Kosten | Cursor-Anmeldung → Dashboard-API | v3 |
| **Prepaid** (OpenRouter, DeepSeek, Moonshot, Fireworks) | Restguthaben, **echter** Betrag | API-Key aus Umgebungsvariable oder Schlüsselbund → Balance-Endpunkt | v3 |
| **RTK-Ersparnis** | gesparte Tokens, Anteil, gefilterte Befehle je Zeitraum (alle Clients) | `rtk gain --format json --daily`, lokal aufgerufen (macOS: `/opt/homebrew/bin`, `/usr/local/bin`, `~/.cargo/bin`, `~/.local/bin`; Windows: `.cargo\bin`, `.local\bin`, `PATH`) | v2 ✅ |
| **Verbrauch & API-Vergleichswert** | Tokens pro Tag und Modell (in/out/Cache) → Listenpreis-Gegenwert | `~/.claude/projects/**/*.jsonl` bzw. Session-Logs der CLI × mitgelieferte Preistabelle | v2 |

### Wichtige Randbedingungen

- **Die Usage-Endpunkte sind undokumentiert und hart rate-limitiert.** Intervalle unter
  300 s liefern Fehler. Standardintervall daher **300 s**, gemeinsamer Cache über alle
  Konsumenten, bei HTTP 429 die letzten Werte mit Pause-Symbol und Retry-After zeigen
  statt leerer Anzeige.
- **Token nicht selbst erneuern** (Abweichung von claudebar): Ein Refresh rotiert das
  Refresh-Token; ohne Zurückschreiben wäre die CLI danach abgemeldet, und Zurückschreiben
  verbietet „Zugangsdaten nur lesen“. Abgelaufenes Token → Hinweis „Claude Code / Codex
  einmal starten“; die CLI erneuert es selbst.
- **Die Claude-Desktop-App erneuert den Schlüsselbund-Eintrag nicht** (verifiziert
  02.10.2026): Ihre Code-Sitzungen laufen mit Zugangsdaten der Desktop-App
  (`CLAUDE_CODE_SDK_HAS_HOST_AUTH_REFRESH`), `Claude Code-credentials` bleibt liegen und
  läuft nach 8 h ab. Wer nur die Desktop-App nutzt, sieht darum „Anmeldung abgelaufen“,
  obwohl Claude funktioniert. Erst ein Start von `claude` im Terminal erneuert es
  (`claude auth status` reicht nicht). Weil die Ablaufzeit lokal geprüft wird, zählt
  dieser Fehler nicht gegen das Abfrageintervall: Die App liest die Zugangsdaten alle
  30 s neu und fragt ab, sobald ein gültiges Token da ist.
- Endpunkte (verifiziert 28.09.2026 an claudebar/codexbar und live auf diesem Mac):
  - Claude: `GET https://api.anthropic.com/api/oauth/usage`, Header
    `Authorization: Bearer …`, `anthropic-beta: oauth-2025-04-20`. Antwort:
    `five_hour`/`seven_day`/`seven_day_opus`/`seven_day_sonnet` je `{utilization 0–100,
    resets_at ISO}`, zusätzlich `limits[]` (`kind: weekly_scoped`,
    `scope.model.display_name`, z. B. „Fable“), `extra_usage {is_enabled, monthly_limit,
    used_credits, currency, decimal_places}` in der kleinsten Einheit (Cent).
    Stand 04.11.2026: `five_hour` ist `null`, `seven_day` weiter gefüllt, `limits[]`
    enthält zusätzlich `kind: weekly_all` (`scope: null`) mit `percent` und `resets_at`;
    `extra_usage` nennt `currency: "EUR"` und `decimal_places: 2`. Der Parser liest alle
    Felder tolerant: Ohne `five_hour` entfällt die Zeile „Session“, fehlt `seven_day`,
    kommt die Woche aus `weekly_all`; nur eine Antwort ganz ohne Limit ist `badResponse`.
    Ohne `currency` (ältere Antworten) gilt Dollar.
  - Codex: `GET https://chatgpt.com/backend-api/wham/usage`, Header
    `Authorization: Bearer <tokens.access_token>`, `chatgpt-account-id: <tokens.account_id>`
    aus `~/.codex/auth.json`. Antwort: `rate_limit.primary_window`/`secondary_window` je
    `{used_percent, reset_at (Unix), limit_window_seconds}` — neuere Konten haben nur ein
    Wochenfenster in `primary_window` —, `code_review_rate_limit`,
    `additional_rate_limits[]`, `credits {has_credits, unlimited, balance}`.
- Claude-Zugangsdaten liegen auf diesem Mac **in beiden Quellen** (Schlüsselbund und
  Datei, beide aktuell). Die App liest beide und nimmt das später ablaufende Token.
  Schlüsselbund über `/usr/bin/security`, weil Claude Code den Eintrag damit anlegt —
  so gibt es keine Rückfrage bei jedem neuen (ad-hoc-signierten) Build.
- **macOS-Unterschied zu Linux:** Claude Code legt die Zugangsdaten in den Schlüsselbund
  (Dienst `Claude Code-credentials`). Eine vorhandene `~/.claude/.credentials.json` kann
  veraltet sein — Schlüsselbund zuerst, Datei als Fallback.

### Antigravity (verifiziert 05.10.2026, Google AI Plus, `agy` 1.2.17)

- **Die Gemini CLI fällt weg:** Google lässt private Konten dort nicht mehr anmelden
  („migrate to the Antigravity suite“). Quelle ist die Antigravity-CLI `agy`.
- **Zugangsdaten:** Schlüsselbund, Dienst `gemini`, Konto `antigravity`, Wert
  `go-keyring-base64:<Base64(JSON)>` mit `token.access_token`, `token.expiry` (ISO mit
  Zeitzone) und `id_token` (E-Mail). Projekt-ID in
  `~/.gemini/antigravity-cli/cache/default_project_id.txt`.
- **Endpunkte** (POST, JSON): `retrieveUserQuotaSummary` mit `{"project": …}` liefert
  `groups[]` („Gemini Models“, „Claude and GPT models“) mit `buckets[]` aus `bucketId`,
  `window` (`weekly`), `resetTime`, `remainingFraction`. `loadCodeAssist` mit
  `{"metadata": {"ideType": "ANTIGRAVITY"}}` liefert `paidTier.name` („Google AI
  Plus“). proto3 lässt Nullwerte weg: fehlendes `remainingFraction` heißt ausgeschöpft.
- **User-Agent muss `antigravity` enthalten**, sonst 403 „no valid license“. Die App
  sendet `antigravity (TokenStats)` – erkennbar, wer fragt.
- **Token lebt 1 h und wird nicht erneuert** (wie bei Claude, §4). Erneuert wird es nur,
  während `agy` auf diesem Mac läuft; die Antigravity-Desktop-App hat ein eigenes Token
  (s. u.), genau wie die Claude-Desktop-App. Ein abgelaufenes Token ist trotzdem kein
  Fehler, sondern der Normalfall zwischen zwei `agy`-Sitzungen: Die App zeigt den
  letzten Stand mit grauem Hinweis, der sagt, dass Nutzung auf anderen Geräten oder in
  der Desktop-App bis zum nächsten `agy`-Start fehlt. Ein Fenster springt nach seinem
  Reset auch ohne Abfrage auf 0 %. Selbst erneuern hieße, Client-ID und -Secret von `agy` in die
  App zu übernehmen – das verbietet sich.
- Die Desktop-App Antigravity (VS-Code-Fork) legt ihr Token in
  `~/Library/Application Support/Antigravity/User/globalStorage/state.vscdb` ab; nicht
  genutzt, weil `agy` eine saubere Schlüsselbund-Quelle bietet.

### Ollama Cloud (Balance/Usage live verifiziert 13.10.2026, Plan Pro)

- **Kein zusätzlicher API-Key nötig, die App verwendet eine Signatur.** `ollama signin` verknüpft den lokalen Schlüssel
  `~/.ollama/id_ed25519` (OpenSSH, Ed25519, unverschlüsselt) mit dem Konto. Signiert wird
  `<METHOD>,<path>?ts=<Unix-Sekunden>`, Header `Authorization: Bearer
  <Base64(SSH-Blob)>:<Base64(Signatur)>`, URL mit demselben `?ts=` – wie in der Ollama-CLI
  (`auth/auth.go`, `app/ui/ui.go`). Der Schlüssel wird nur gelesen und verlässt den Mac
  nicht; der Zeitstempel verhindert, dass eine Signatur später wiederverwendet wird.
- **`GET /api/balance`:** Bei bisherigen Plänen liefert `included.session|weekly`
  jeweils `remaining_percent` (0–100 verbleibend) und `resets_at` (UTC). Angezeigt wird
  `(100 - remaining_percent) / 100` als verbrauchter Anteil, mit Reset und Pace-Marke
  für die bekannten Fensterlängen 5 h bzw. 7 d.
- **Guthabenpläne** (Antwortform aus der offiziellen Dokumentation): `included` enthält
  `balance_usd`, `allowance_usd` und `period.until`. Das Monatslimit ergibt sich aus
  `1 - balance_usd / allowance_usd`. Bei einem Kontingent von 0 wird kein Prozentwert
  erfunden. Monatsfenster haben keine feste Länge und deshalb keine Pace-Marke.
  `purchased.balance_usd` ist das verfügbare Zusatzguthaben. Nullbeträge sind gültig.
- **`GET /api/usage`:** liefert inzwischen `range`, `scope`, `totals` und `buckets`
  statt `limits`. Standardzeitraum `7d`: sieben vollständige UTC-Tage plus heute.
  `totals.request_count` steht bei bisherigen Plänen allein; Guthabenpläne liefern
  zusätzlich `usage_usd`, `input_tokens`, `cached_input_tokens` und `output_tokens`.
  Fehlende Beträge oder Tokens werden nicht als 0 ausgegeben. Der gelieferte Betrag
  heißt „Verbrauch“; aus dem Antwortfeld geht keine erfolgte Abrechnung hervor.
- **Keine geschätzten Restanfragen und keine Aufschlüsselung je Modell:** Die neue
  API liefert bisher nur Gesamtwerte. Statistik und Plan werden ergänzend geladen;
  Fehler dort blenden gültige Limits/Guthaben nicht aus.
- API-Dokumentation: https://docs.ollama.com/api/balance und
  https://docs.ollama.com/api/cloud-usage. Beide Endpunkte erlauben 10 Anfragen pro
  Minute und Nutzer; das bestehende Abfrageintervall von mindestens 300 s bleibt.
- **`POST /api/me`:** `Plan` („pro“), `Name`, `Email`.
- Den Schlüssel gibt es auch ohne Cloud-Konto (nur lokale Modelle). Dann dürfte der
  Server mit 401/403 antworten (nicht live geprüft), und die App zeigt „»ollama signin«
  ausführen“.

- **Abgemeldete CLI** (beobachtet 07.10.2026, Claude Code 2.1.290): Nach `/logout` oder
  gescheiterter Erneuerung bleibt der Schlüsselbund-Eintrag stehen, `accessToken` und
  `refreshToken` sind aber leer, `expiresAt` ist 0. Dann gilt „nicht angemeldet“ mit
  Hinweis auf `claude auth login` – die Datei `~/.claude/.credentials.json` ist in dem
  Fall nur ein veralteter Rest und wird nicht als Ersatz gelesen.

### Aktualität je Anbieter (Stand 05.10.2026)

Limits sind kontoweit (alle Geräte, Browser, Desktop-Apps), brauchen aber ein gültiges
Token, das nur die CLI auf diesem Mac erneuert. Lebensdauer: Claude 8 h, Codex 10 Tage,
Antigravity 1 h, Ollama unbegrenzt (Schlüssel statt Token, Ollama muss nicht laufen).
Der Verbrauch kommt aus den lokalen Logs und enthält nur diesen Mac – die Fußnote der
Seite sagt das ausdrücklich. Übersicht für Nutzer: README „Wie aktuell sind die Zahlen?“.

### Mehrere Konten je Anbieter (Konzept und Umsetzung 27.11.2026)

Bisher galt: ein Anbieter = ein Konto. Wer zwei Claude-Abos hat (z. B. privat und
Firma, oder zwei Max-Konten), sah nur das Standardkonto. Neu: **Ein Anbieter hat 1…n
Konten. Limits gelten je Konto, Verbrauch je Anbieter.**

**Begriffe.** *Anbieter* (`kind`: `claude`, `codex`, …) ist der Dienst, *Konto* ist eine
Anmeldung mit eigenem Token und eigenem Kontingent. Jede Instanz eines `UsageProvider`
steht für genau ein Konto. Bei Anbietern mit nur einer Quelle (Antigravity, Ollama)
bleibt es bei einer Instanz.

**Wie mehrere Konten lokal entstehen** (verifiziert 27.11.2026, Claude Code 2.1.x):

- **Claude Code:** `CLAUDE_CONFIG_DIR=<ordner> claude` startet mit eigener Konfiguration
  und eigener Anmeldung. Zugangsdaten liegen dann im Schlüsselbund unter dem Dienst
  `Claude Code-credentials-<erste 8 Hex-Zeichen von SHA-256(Ordnerpfad)>` (ohne
  Variable: `Claude Code-credentials`), als Fallback in `<ordner>/.credentials.json`.
  Die Kontodaten (`oauthAccount`: E-Mail, Anzeigename, `accountUuid`) stehen in
  `<ordner>/.claude.json` statt in `~/.claude.json`, die Logs in `<ordner>/projects`.
  Dieses `projects` ist oft per Symlink mit `~/.claude/projects` geteilt.
- **Codex:** `CODEX_HOME=<ordner> codex` → `<ordner>/auth.json`, Logs in
  `<ordner>/sessions` und `archived_sessions`.
- **Antigravity, Ollama:** Je Mac gibt es nur eine Quelle (ein Schlüsselbund-Eintrag bzw.
  `~/.ollama/id_ed25519`). Das Modell trägt mehr Konten, die Quelle liefert aber nur eins.

**Erkennung** (`AccountDiscovery`). Sie liest nur Ordnerlisten und Kontodateien, keine
Tokens:

1. Das Standardkonto wie bisher (`~/.claude`, `~/.codex`, …).
2. Automatisch: Ordner direkt im Home, deren Name mit `.claude-`/`.claude_` bzw.
   `.codex-`/`.codex_` beginnt und die eine Kontodatei enthalten (`.claude.json` bzw.
   `auth.json`). Das deckt die gängige Konvention `~/.claude-2` oder `~/.claude-work` ab.
3. Von Hand: Einstellungen → Konten → „Ordner hinzufügen …“ für beliebige Orte.
   Umgebungsvariablen helfen nicht, weil eine per Finder gestartete App die
   Shell-Umgebung nicht sieht.
4. **Doppelte Anmeldungen** (zwei Ordner, dasselbe Konto, also gleiche `accountUuid` bzw.
   ChatGPT-`account_id`, oder derselbe echte Ordnerpfad) werden nur einmal abgefragt und
   angezeigt. Es gilt der zuerst gefundene Ordner in der Reihenfolge Standard, automatisch,
   von Hand. Sonst zählten beide Abfragen gegen dasselbe Rate-Limit, und die Zahlen stünden
   doppelt da. Der zweite Ordner bleibt aber als Eintrag stehen (`AccountEntry`, Zustand
   „doppelt“): Die Einstellungen sagen „… gehört zum selben Konto wie „Privat“ und wird
   nicht doppelt gezeigt“, ein Ordner „von Hand“ lässt sich dort entfernen. Vorher wurde er
   stumm verworfen – der Klick auf „Hinzufügen“ bewirkte scheinbar nichts, und der Pfad lag
   unsichtbar in `accountFolders`.
5. **Fehlende Ordner und fehlende Anmeldung** (nur Ordner „von Hand“): Fehlt der Ordner
   (Laufwerk nicht eingehängt), bleibt das Konto mit „Ordner nicht gefunden …“ sichtbar –
   in den Einstellungen mit „Entfernen“, im Popover grau mit „!“ – und wird nicht abgefragt.
   Ist das Laufwerk wieder da, erscheint es von selbst wieder. Fehlt die Kontodatei, sagt
   die Zeile „Keine Anmeldung in diesem Ordner“ samt Befehl (`CLAUDE_CONFIG_DIR=… claude`
   bzw. `CODEX_HOME=… codex login`). Claude-Ordner ohne `.claude.json` werden trotzdem
   abgefragt (die Anmeldung liegt im Schlüsselbund; ohne sie scheitert die Abfrage lokal,
   ohne Anfrage), Codex ohne `auth.json` nicht.
6. Die Erkennung läuft beim Start, bei jeder Änderung in den Einstellungen und höchstens
   einmal pro Minute im Abfragetakt. Ein neu angelegtes Konto erscheint also ohne
   Neustart.

**Kennungen.** Das Standardkonto behält die Anbieter-ID (`claude`). Cache (`state.json`),
„Fester Wert“, Widget-Konfiguration und `tokenstats://`-Links bleiben damit gültig. Weitere
Konten heißen `claude@<8 Hex von SHA-256(Ordnerpfad)>`. Die ID ist stabil und enthält
weder Pfad noch E-Mail, darum taugt sie für `widgets.json`, iCloud und URLs. Bei Claude
ist der Hash zugleich das Suffix des Schlüsselbund-Dienstes.

**Bezeichnung.** Die eigene aus den Einstellungen, sonst der lokale Teil der E-Mail
(`frank` aus `frank@…`), sonst der Anzeigename, sonst der Ordnername (`claude-2`). Hat ein
Anbieter nur ein Konto, steht wie bisher nur „Claude“. Eigene Bezeichnungen haben
**höchstens 24 Zeichen** (Sven, 27.11.2026): Die Grenze gilt bei der Eingabe, angezeigt wird
nie gekürzt – nirgends Auslassungspunkte, lange Namen brechen um. So braucht ein Name im
Widget höchstens zwei Titelzeilen.

**Anzeige.**

- **Tabs und Kontoleiste** (Designer-Entwurf 27.11.2026, von Sven freigegeben): Die
  Anbieter-Tabs bleiben fest wie vor den Konten, ein Tab je Anbieter auf beiden Seiten; der
  Punkt zeigt das knappste Konto des Anbieters. Hat ein Anbieter mindestens zwei sichtbare
  Konten, steht darunter **nur auf „Limits“** eine Kontoleiste: Chips mit Zustandspunkt und
  Bezeichnung, Standardkonto zuerst, dann nach Bezeichnung. Die Leiste **bricht um**, nichts
  wird gekürzt, es gibt kein `+n` für Konten. Verworfen: ein Tab je Konto. Schon bei drei
  Claude-Konten und Codex rutschte Codex ins `+n`-Menü, Bezeichnungen wurden nach 11
  Zeichen gekürzt („Kunde Schmid…“ zweimal), und die Tabs sprangen beim Wechsel auf
  „Verbrauch“ (ein Tab je Anbieter) um. Beim Öffnen ist das knappste Konto gewählt; ein
  Klick auf den Anbieter-Tab kehrt zum zuletzt gewählten Konto des Anbieters zurück.
- **Fehlerkonten** (Ordner fehlt, keine Anmeldung, Abruffehler ohne Stand) bleiben grau mit
  „!“ in der Kontoleiste. Ihre Seite nennt den Grund in einem Satz (Sven, 27.11.2026).
  „Einstellungen öffnen“ gibt es nur bei Einrichtungsfehlern (Ordner fehlt, keine Anmeldung
  im Ordner), nicht bei Abruffehlern wie „Anmeldung abgelaufen“ (Sven, Antwort zu PR #5).
- **Kopfzeile des Tabs:** „Claude · frank“, Plan, Zustands-Chip; darf zweizeilig werden.
  Die Fußzeile nennt weiter den Kontonamen, ungekürzt.
- **Menüleiste und Popover-Kopf:** knappstes Limit über alle Konten. Der Tooltip nennt
  das Konto („Claude · frank · Woche: 82 %“). „Fester Wert“ ist je Konto wählbar.
- **Abfragen:** Jedes Konto hat eigenes Token, eigenes Intervall (≥ 300 s), eigenes
  Retry-After. Ein 429 bei Konto A pausiert Konto B nicht.

**Verbrauch je Anbieter, nicht je Konto** (Anzeige; die Zuordnung im Aggregat steht unten).
Die JSONL-Logs nannten bis November 2026 kein Konto, und der
`projects`-Ordner ist oft zwischen den Konfigurationsordnern geteilt (so auf diesem Mac).
Eine Zuordnung wäre geraten. Darum:

- Der Ledger liest die Logs aller Konten eines Anbieters. Ordner mit demselben echten
  Pfad (Symlink) liest er nur einmal. Die Dateischlüssel sind relativ zum Ordner, und
  Claude dedupliziert zusätzlich über `message.id:requestId`. Nichts zählt doppelt, und
  das Schema bleibt gleich.
- Auf der Seite „Verbrauch“ fallen die Tabs auf einen je Anbieter zusammen, sonst
  stünden dieselben Zahlen zweimal da. Die Auswahl des Kontos bleibt für „Limits“
  erhalten.
- Der Abo-Vergleich summiert die bekannten Planpreise aller Konten des Anbieters
  („Abo 400 $ / Monat“, Kopfzeile „2 Konten“). Mit zwei Max-Abos wäre der Vergleich gegen 200 $
  sonst unehrlich. Die Fußnote sagt, dass alle Konten zusammengerechnet sind.
- Ausgeblendete Konten fließen weder in Limits noch in Verbrauch ein. Liegen ihre Logs
  in einem geteilten Ordner, zählen sie über das sichtbare Konto trotzdem mit.

**Kontozuordnung im Aggregat (Schema 3, Issue B1, 18.12.2026).** Neuere Logs nennen doch ein
Konto (Konzept `docs/konzept-nextcloud-abgleich.md` §2.2): Claude Code ab 2.1.319 mit
`session-owner`-Zeilen (`accountUuid`, `organizationUuid`), Codex mit
`session_meta.creator_account_id`. `usage.sqlite` führt darum Tokens je Tag, **Konto** und
Modell. Regeln (§2.3): Konto aus der letzten `session-owner`-Zeile vor der Antwort bzw. aus
`session_meta`; Subagent (`<sitzung>/subagents/*.jsonl`) wie die Elternsitzung; sonst der
Log-Ordner, wenn er (echter Pfad) genau einem erkannten Konto gehört, auch ausgeblendete
zählen mit; sonst „Nicht zugeordnet“ (leeres Konto). Geraten wird nicht. Gespeichert wird nur
der Kontoschlüssel `UsageAccountKey` (TokenStatsCore): SHA-256 über
`tokenstats:konto:v1:claude:<accountUuid>:<organizationUuid>` bzw.
`tokenstats:konto:v1:codex:<account_id>`, 32 Hex-Zeichen – keine Kennung, keine E-Mail,
keine Bezeichnung. **Migration von Schema 2:** Das alte Aggregat bleibt als `legacy_daily`
stehen, Lesestände werden verworfen und alle Logs neu eingelesen. Was `legacy_daily` je Tag,
Modell und Tokenart mehr hat als das neu Eingelesene, zählt bei der Abfrage als „Nicht
zugeordnet“ – so bleiben Tage erhalten, deren Logs schon gelöscht sind, und kommen später
Logs dazu, schrumpft der Rest, statt doppelt zu zählen. Sichtbar ist davon noch nichts: Die
Seite „Verbrauch“ summiert weiter über alle Konten (Anzeige je Konto folgt mit B2).
Bekannte Randfälle (Sven, 24.12.2026): Wechselt eine Sitzung nach einem Subagenten das Konto,
zählen dessen Tokens beim späteren Konto, weil der Subagent das zuletzt genannte Konto der
Elternsitzung erbt. Steht dieselbe Antwort in zwei unterschiedlich zugeordneten Dateien, kann
sie sich auf zwei Konten verteilen; die Summe stimmt in beiden Fällen, das Zweite löst B2
(#19). Der Kontoschlüssel steht in `daily.account` ohne Anbieter-Präfix; `c:` kommt erst mit
dem Übertragungsformat (B3, #20).

**Einstellungen, Kontenabschnitte** (Entwurf und Feldplan vom 27.11.2026, aufgeräumt nach
dem Entwurf vom 17.12.2026). Eigene Abschnitte „Claude-Konten“, „Codex-Konten“, „Weitere
Anbieter“. Jede Kontozeile: **beschriftete Checkbox** mit der Bezeichnung (Klick auf den
Namen schaltet; angehakt = anzeigen; fehlt der Ordner, bleibt sie leer und deaktiviert),
rechts die Herkunft als ruhiger Text („Standard“, „Automatisch gefunden“, „Von Hand“) und
ein **⋯-Menü** („Bezeichnung ändern …“, „Im Finder zeigen“, bei Ordnern „von Hand“
„Entfernen“). Darunter eine Sekundärzeile „E-Mail · Ordner“, ungekürzt; passt der Ordner
nicht mehr in die Zeile, steht er auf einer eigenen (`ViewThatFits`), erst als letzter
Ausweg wird er in der Mitte gekürzt. Der Tooltip nennt den vollen Pfad. „Bezeichnung ändern
…“ öffnet ein Feld über die volle Breite mit „Fertig“ (Enter übernimmt, Esc bricht ab),
Platzhalter ist die automatische Bezeichnung, darunter „Leer lassen für „arbeit“ (aus der
E-Mail). Höchstens 24 Zeichen.“ – so stehen bei acht Konten nicht acht Textfelder da.
Fehler stehen als Satz in der Zeile, ohne Hintergrundfläche: „Ordner nicht gefunden.
Laufwerk nicht eingehängt?“ (rot, der volle Satz im Tooltip), „Keine Anmeldung in diesem
Ordner.“ (orange) mit „Anmeldebefehl kopieren“ (Befehl im Tooltip und in der
Zwischenablage). Ein doppelter Ordner ist eine Zeile mit „Doppelt“ und „Selbes Konto wie
„Privat“, wird nicht doppelt gezeigt.“ Am Ende jedes Abschnitts „Weiteres Konto ⓘ“ mit
„Ordner hinzufügen …“ (`NSOpenPanel` mit versteckten Dateien); das ⓘ zeigt den Befehl des
Anbieters (`CLAUDE_CONFIG_DIR=~/.claude-2 claude` bzw. `CODEX_HOME=~/.codex-2 codex`) mit
Kopieren-Knopf und „Ordner wie ~/.claude-2 findet Token Stats selbst. Ausgeblendete Konten
werden nicht abgefragt.“ Ein neuer Ordner erscheint sofort als Zeile, nie stumm verworfen.
Ohne Claude- und Codex-Konto: „Noch kein Konto gefunden“ mit Satz und beiden Knöpfen.
Antigravity und Ollama: Checkbox, als Fußnote des Abschnitts „Eine Quelle je Rechner,
keine weiteren Konten möglich.“ Ein ausgeblendetes Konto wird nicht abgefragt, verbraucht
also kein Rate-Limit. Die Einstellungen wirken sofort. Gespeichert wird in den
UserDefaults: `accountLabels` (ID → Text), `hiddenAccounts` (IDs), `accountFolders`
(Anbieter → Pfade).

**Befehle in Hinweisen** (in »…«) stehen auf allen Plattformen als eigene Zeile in
Monospace und werden nie abgeschnitten. Umbrochen wird zuerst an Leerzeichen; ist ein Teil
zu breit, nach `=`, sonst nach `/` (Windows auch `\`), sonst nach `- _ . :`, ohne
Trennstrich; erst als letzter Ausweg nach einem beliebigen Zeichen. Nie nach einem „.“, mit
dem ein Name beginnt (`~/.claude`), so wandert ein Pfadstück ganz in die nächste Zeile. Folgezeilen sind 2 Zeichen eingerückt. „Befehl
kopieren“ kopiert den ganzen Befehl (macOS `CommandText`/`CommandWrap`, Windows
`CommandText.cs`, Linux `wrap_command`/`wrapCommand`).

**Hinweistexte** nennen den Ordner. Ein abgelaufenes Token im zweiten Konto sagt
„»CLAUDE_CONFIG_DIR=~/.claude-2 claude« im Terminal starten“, denn ein schlichtes `claude`
erneuert nur das Standardkonto.

**Widgets und iPhone.** `WidgetSnapshot.Provider` bekommt `kind` und `kindName`
(optional, alte Dateien bleiben lesbar, Version bleibt 1). `name` ist der Tab-Titel mit
Bezeichnung. Das Widget „Limits“ wählt ein **Konto aus einer dynamischen Liste**
(`AppEntity`, gelesen aus `widgets.json`; Auflösung in `LimitsAccounts`, TokenStatsCore):
„Knappstes Limit“ (Standard), dann je Anbieter seine Konten. Ein Anbieter mit mehreren
Konten hat einen eigenen Abschnitt; erster Eintrag ist **„Claude – knappstes Konto“**
(`claude@knappstes`, analog `codex@knappstes`), dann die Konten, das Standardkonto mit
„Standard“ markiert. Bei vielen Einträgen sucht das Suchfeld der Systemliste
(`EntityStringQuery`).

- **Gespeichertes `claude` = Standardkonto** (Sven, 27.11.2026, Variante B): wie vor den
  Konten. Bestehende Widgets zeigen nach dem Update dasselbe Konto. Wer das wechselnde
  knappste Konto will, wählt es ausdrücklich; dann steht „knappstes Konto“ als Pflichtdetail
  im Kopf, sonst nur der Tarif. Verworfen (Variante A): `claude` als knappstes Konto – das
  Widget spränge still auf ein anderes Konto, und das Standardkonto bräuchte eine neue ID.
- **Migration:** Der frühere Enum-Parameter `provider` (`LimitsProviderOption`, Rohwerte
  `tightest`, `antigravity`, `claude`, `codex`, `ollama`) bleibt mit gleichem Namen und Typ
  im Intent, ausgeblendet über `parameterSummary`. Neu ist der Parameter `account`.
  Solange `account` leer ist, gilt der alte Wert. So muss WidgetKit keinen gespeicherten
  Enum-Wert in eine Entity umwandeln – ob es das könnte, ist nicht dokumentiert.
- **Ausgeblendetes Standardkonto:** Ein Widget auf „Claude“ weicht auf das Claude-Konto mit
  dem knappsten Limit aus, mit „knappstes Konto“ im Kopf; die Liste sagt „ausgeblendet –
  zeigt knappstes Konto“ (Sven, Antwort zu PR #5).
- **Fehlt ein anderes gewähltes Konto** (`claude@…`, ausgeblendet oder Ordner entfernt), zeigt
  das Widget kein anderes, sondern seinen letzten Namen und „Konto ausgeblendet oder Ordner
  fehlt. Widget bearbeiten und ein anderes Konto wählen.“ Die Liste nennt es „Claude · Kunde A“
  mit „nicht mehr da“, nie `claude@…`. Dafür schreibt die App `accountNames` (Konto-ID → letzter
  Titel, nur Titel) in `widgets.json` (optional, Version bleibt 1). Damit die Liste nicht
  ohne Ende wächst: Titel aktueller Konten immer, verschwundene 180 Tage ab dem letzten
  Sehen und höchstens 50 davon; danach heißt ein solches Konto „Claude · Konto“.
- **Klein und mittel:** Passen nicht alle Limits, stehen die knappsten absteigend nach Prozent
  (bei Gleichstand in der Reihenfolge der App), die übrigen als „+1 Limit“ bzw. „+N Limits“ im
  Kopf (Sven, 27.11.2026). Passen alle, bleibt die Reihenfolge der App.
- **Großes Widget:** alle sichtbaren Konten, auch Fehlerkonten. Passen die Abschnitte mit
  allen Limits nicht, eine Tabelle „Konto | Knappstes Limit“ (eine Zeile je Konto, Fehler
  zuerst, dann nach knappstem Limit absteigend), passt auch die nicht, eine Sammelzeile
  „+7 weitere Konten · höchstens 26 %“ (`ViewThatFits`). Nichts fällt still weg. Das
  einheitliche Layout aller Widgets (Stufenleitern, Maße) regelt der Entwurf „Widgets
  einheitlich“.

Das Widget „Verbrauch“ bleibt je Anbieter und trägt dessen Namen. Die iOS-App zeigt die
Konten über denselben Stand automatisch als eigene Abschnitte.

**Windows und Linux.** Der Windows-Port setzt dasselbe Modell um: Erkennung von
`%USERPROFILE%\.claude-*`/`.codex-*`, Ordner in den Einstellungen, gleiche Kennungen
(Hash über den Windows-Pfad), Tabs, Abschnitt „Konten“, Verbrauch über alle Konten. Die
Zugangsdaten liegen dort nur in `<ordner>\.credentials.json`. Die Linux-Widgets erkennen für Codex
`~/.codex-*`, `CODEX_HOME` und `TOKENSTATS_CODEX_DIRS`, für Claude
`~/.claude-*`, den Ordner aus `CLAUDE_CONFIG_DIR` und Ordner aus
`TOKENSTATS_CLAUDE_DIRS` (durch `:` getrennt), weil sie keine Einstellungsseite haben.
Aufbau wie auf dem Mac: fester Eintrag „Claude“, darunter auf „Limits“ die umbrechende
Kontoleiste (GTK `Gtk.FlowBox`, Plasma `Flow` statt einer `TabBar`, die die Breite aufteilt
und Titel kürzt). Ein Ordner aus `TOKENSTATS_CLAUDE_DIRS`, den es nicht gibt, bleibt grau
mit „!“ und Hinweis. Windows-Hinweise nennen Befehle in PowerShell-Form
(`$env:CLAUDE_CONFIG_DIR="…"; claude`).

**Demo-Konten.** `TOKENSTATS_DEMO_ACCOUNTS=1` (nur Debug-Build; Zustände `one`, `multi`,
`many`, `empty`, `invalid`) ersetzt die Erkennung durch erfundene Konten (`DemoAccounts` in
TokenStatsCore), für `TOKENSTATS_OPEN_SETTINGS` und `make screenshots`. Bezeichnungen und
Ausblenden wirken dann nur im Speicher, nie in den UserDefaults.

**Abgrenzung:** Account-Wechsel (§7) ist ein anderes Thema. Er tauscht das aktive Login
einer CLI. Mehrere Konten zeigen dagegen parallel angemeldete Logins an, ohne an den
Zugangsdaten etwas zu ändern.

### Gestaffelte Preise (Stand 09.10.2026)

Claude Haiku 5.5 kostet bei Anfragen über 100.000 Tokens (inkl. Cache-Reads und
-Writes) das Fünffache. Das Aggregat zählt je Tag und Modell und kennt einzelne
Anfragen nicht mehr; die Preistabelle führt darum den Preis bis 100.000 Tokens, und
der API-Vergleichswert fällt bei langen Anfragen zu niedrig aus. Genauer ginge es nur,
wenn der Parser Anfragen über der Schwelle als eigenes Pseudo-Modell zählt.

### Verbrauch aus den Logs (verifiziert 28.09.2026)

- **Claude:** Jede Antwort steht mehrfach im Log (eine Zeile je Inhaltsblock), und die
  `output_tokens` wachsen dabei — die **letzte** Zeile ist maßgeblich. Deduplizierung
  global über `message.id:requestId` (fortgesetzte Sessions kopieren den Verlauf). Wie
  ccusage die erste Zeile zu nehmen, zählt hier ~9 % Output zu wenig. Liegt eine Antwort
  zwischen zwei Einlesedurchläufen, wird der Output-Zuwachs nachgetragen.
  Cache-Write getrennt nach `ephemeral_5m` / `ephemeral_1h` (1 h kostet 2 × Input, 5 min 1,25 ×).
- **Codex:** `event_msg`/`token_count` mit kumulierten Summen (`total_token_usage`);
  gezählt wird die Differenz zum vorherigen Stand derselben Datei, Modell aus
  `turn_context`. `input_tokens` enthält die Cache-Reads (`cached_input_tokens`) und wird
  getrennt ausgewiesen. Dateien wandern von `sessions/` nach `archived_sessions/`; der
  Lesestand hängt am Dateinamen.
- Erstes Einlesen auf diesem Mac: 1.823 Dateien / ~3,3 GB in ~36 s, danach inkrementell
  (Offset je Datei, Takt 60 s und beim Öffnen des Popovers). Aggregat in
  `~/Library/Application Support/TokenStats/usage.sqlite`; der Betrag wird erst bei der
  Abfrage aus Tokens × Preistabelle berechnet, eine neue Preistabelle wirkt also sofort.

### Preise: abrufen geht nicht, rechnen schon

- Der Usage-Endpunkt liefert Prozentwerte und Reset-Zeiten — **keine Tokenzahlen und
  keine Beträge.** Für Abo-Verbrauch existiert keine Abrechnung pro Nachricht.
- Tokenzahlen liegen vollständig lokal in `~/.claude/projects/**/*.jsonl`: pro Nachricht
  Input, Output, Cache-Write, Cache-Read, teils mit von Claude Code selbst berechneten
  Kosten. Gleiche Quelle wie `ccusage`.
- Preise kommen aus einer **mitgelieferten Preistabelle mit Datumsstempel**, die bei
  App-Updates aktualisiert wird (`ccusage` nutzt eine gepinnte LiteLLM-Preisliste).
  Kosten = Input × Preis + Output × Preis + Cache-Write + Cache-Read, pro Ereignis mit
  dem Preis von dessen Zeitstempel.
- Deshalb heißt die Zahl **„API-Vergleichswert“**, nicht „Kosten“. Beträge von
  Prepaid-Anbietern sind dagegen echt und werden als `abgerechnet` gekennzeichnet,
  berechnete als `berechnet`.

---

## 7. Architektur

- **Swift + SwiftUI**, Agent-App ohne Dock-Icon (`LSUIElement`), ab macOS 14.
  Symbol über `NSStatusItem` + `NSPopover` statt `MenuBarExtra`, weil `MenuBarExtra`
  keinen Rechtsklick kennt (§2); Inhalte von Popover und Einstellungen sind SwiftUI.
  Kein Framework, keine Laufzeit — ein signiertes `.app`.
- Autostart über `SMAppService` (kein LaunchAgent-Plist von Hand).
- Icon als Template-Symbol; Füllstand ggf. über `variableValue`.
- **Ein Protokoll pro Anbieter** — neue Clients sind eine Datei, die UI bleibt unberührt.
  Genau deshalb decken die Omarchy-Widgets so schnell >20 Agents ab.

```swift
protocol UsageProvider {
    var id: String { get }              // "claude", "codex", …
    var displayName: String { get }
    func isInstalled() -> Bool          // Credential-Quelle vorhanden?
    func fetch() async throws -> ProviderSnapshot
}

struct ProviderSnapshot {
    let account: AccountInfo?           // Name, Plan, weitere Logins
    let windows: [LimitWindow]
    let extras: [ExtraValue]            // Beträge, Guthaben, Kleinwerte
    let fetchedAt: Date
    let staleness: Staleness            // frisch | Cache | rate-limited(retryAfter)
}

struct LimitWindow {
    let name: String                    // "Session", "Woche", "Opus"
    let scopeNote: String?              // "5 h", "7 d, alle Modelle"
    let percent: Double                 // 0…1
    let resetsAt: Date?
    let elapsedFraction: Double?        // für die Pace-Marke
}
```

- **Verbrauchs-Pipeline getrennt vom Limit-Abruf:** JSONL-Dateien werden im Hintergrund
  inkrementell eingelesen (Offset je Datei merken) und pro Tag/Modell aggregiert in einer
  kleinen SQLite-Datei gehalten — nicht bei jedem Öffnen neu geparst.
- Zugangsdaten werden **nur gelesen**, nie kopiert, nie ins App-Verzeichnis gespiegelt.
  Es werden ausschließlich die Anbieter-Endpunkte kontaktiert – plus der Update-Feed.
- **Updates über Sparkle:** einmal täglich `https://toolwerk.github.io/token-stats/appcast.xml`
  (seit 0.5.0; bis 0.4.0 `mahype.github.io/token-stats/appcast.xml`, das alte Repo ist archiviert),
  ohne Systemprofil (`SUEnableSystemProfiling` aus); das DMG kommt von GitHub-Releases und
  ist mit Ed25519 signiert, installiert wird beim Beenden. Einzige Verbindung außer den
  Anbieter-Endpunkten, darum abschaltbar. Debug-Builds prüfen nicht, sonst ersetzte
  `make run` sich selbst durch das letzte Release. `CFBundleVersion` = `MARKETING_VERSION`,
  weil Sparkle diese Nummer mit dem Appcast vergleicht.
- Account-Wechsel: inaktive Logins im Schlüsselbund verwahren, Backups der letzten 10
  behalten, Wechsel blockieren solange eine Session läuft (PID-Prüfung analog
  `~/.claude/sessions/<pid>.json`).

### Widgets (Issue #10, umgesetzt 26.10.2026)

Verbrauch und Limits ohne Klick aufs Menüleistensymbol: zwei WidgetKit-Widgets für
Mitteilungszentrale und Schreibtisch, je klein, mittel und groß, auf dem Mac dazu extragroß
(nur Schreibtisch; iOS bleibt bei klein bis groß). Extragroß wird **immer** angeboten, auch
bei nur einem oder zwei Konten – `systemExtraLarge` steht ohne Bedingung in den
`supportedFamilies` (Sven, 27.11.2026).

- **„Verbrauch“:** Tokens und API-Vergleichswert, klein als zwei Kennzahlen, mittel dazu
  das Tagesdiagramm (bei „Heute“ stattdessen Input/Output/Cache), groß zusätzlich die
  Aufschlüsselung je Modell. Zeitraum (Standard „Heute“) und Anbieter (Standard „Alle“)
  sind Widget-Konfiguration per `AppIntent`. Der Zeitraum gilt für alle Größen – auch für
  das kleine Widget, damit die Einstellung nicht in einer Größe wirkungslos ist.
  Der Geldbetrag erscheint nur, wenn „API-Vergleichswert in Geld anzeigen“ an ist.
  Extragroß zeigt das Tagesdiagramm über die volle Breite und die Modelle in zwei Spalten.
- **„Limits“:** die Meter mit Pace-Marke wie im Popover. Klein und mittel zeigen genau ein
  Konto: klein die **zwei knappsten Limits** (bei Claude Woche und Opus; Session steht im
  mittleren Widget und in der App, Sven 27.11.2026), mittel bis zu vier in zwei Spalten.
  Groß und extragroß zeigen alle Anbieter bzw. Konten, Fehlerkonten eingeschlossen.
  Konto wählbar (§6 „Mehrere Konten“), Standard ist „Knappstes Limit“. Reset und Pace stehen in allen Größen
  untereinander; der Zusatz („7 d“, „Wochenlimit“) steht nur in Abschnitten groß/extragroß
  und nur, wenn er passt.
- **Gestaltung (Entwurf „Widgets einheitlich“, 27.11.2026):** Systemschrift in fünf Graden
  (Titel 13/16, Kennzahl 20/24 und 15/18, Zeile 11/14, Meta 10/12), Abstände 3 · 6 · 8 · 12 ·
  16 pt, kein eigener Außenrand, kein `minimumScaleFactor`, nie „…“, nie ein Bruch mitten im
  Wort. Einzeilige Texte haben einen festen Rahmen in Zeilenhöhe. Prozentwerte stehen
  einzeilig in einer mindestens 38 pt breiten Spalte („100 %“ ist der Grenzfall). Farben nur
  aus `Severity` (ab 80 % warn, ab 100 % crit), keine eigenen Schwellen in den Views. Bei
  genau einem Anbieter entfällt der Zustandspunkt im Abschnittskopf, der im Widgetkopf
  bleibt. Jede Größe hat eine
  **Stufenleiter** von reich nach knapp, `ViewThatFits(in: .vertical)` nimmt die erste, die
  ganz passt: klein S1–S8 (Kopf mit Detail → ohne Detail → zweizeilig → Titel am „·“ →
  Kontoname als Titel → Punkt in der Detailzeile → als letzte Stufe Zeichenumbruch), groß
  L1–L5 (Abschnitte mit allen bzw. den zwei knappsten Limits → Tabelle mit einer Zeile je
  Konto und seinem knappsten Limit → mit Sammelzeile „+7 weitere Konten · höchstens 26 %“ →
  Limitname als zweite Zeile unter dem Kontonamen statt in eigener Spalte), extragroß X1–X5
  (Abschnitte über die volle Breite bzw. zweispaltig → eine Tabelle mit zwei Limits je
  Konto → zwei Tabellen nebeneinander, mit Sammelzeile → X5-kurz mit dem Limitnamen unter
  dem Kontonamen). Der Limitname fällt nie weg, bei pausierter Abfrage steht „pausiert“
  mit Pause-Symbol dabei. Zeigt eine Stufe nur einen Teil der Limits (klein, M3, L2, X3),
  sind es die knappsten, **absteigend nach Prozent**; zeigt sie alle, bleibt die
  Reihenfolge der App. Kontonamen in Tabellen haben höchstens drei Zeilen und brechen nur
  am „·“ und an Wortgrenzen; ist ein Wort breiter als die Spalte, scheitert die Stufe –
  auch für Konten in der Sammelzeile, damit ein langer Name nicht nur wegen der Breite in
  der Sammelzeile verschwindet, sondern die Stufe mit breiterer Namensspalte übernimmt.
  In Tabellen stehen Konten mit Fehler oben, dann absteigend nach knappstem Limit; weil
  absteigend sortiert ist, steckt in der Sammelzeile nie ein knapperes Konto als die
  gezeigten (Fehlerkonten darin nennt sie: „· 2 mit Fehler“). Die letzte Stufe jeder Leiter
  prüft nicht streng: Dort brechen einzeilige Texte um, statt am Rand abgeschnitten zu werden. Geprüft gegen die kleinste reale Mac-Kachel
  (164 / 344 × 164 / 344 × 344 / 704 × 344 pt, Rand 18; extragroß aus dem Raster
  abgeleitet, nicht gemessen); Debug-Builds loggen `context.displaySize`. Maße, Stufen und
  Mockups: `konzept.md` des Designers (Thread `design/widgets-einheitlich`). Die Regeln
  (Auswahl, Sortierung, Texte) liegen testbar in `WidgetLayout.swift` in TokenStatsCore.
- **Mehrere Konten je Anbieter (§6), Variante B, Sven 27.11.2026:** Ein
  gespeichertes „Claude“ zeigt das **Standardkonto** – es behält die ID `claude`, bestehende
  Widgets zeigen nach dem Update dasselbe wie vorher. Das knappste Claude-Konto bekommt
  einen eigenen Eintrag „Claude – knappstes Konto“ (ID `claude@knappstes`, erster
  Eintrag der Claude-Gruppe); dort ist das Detail „knappstes Konto“ Pflicht und fällt in
  keiner Stufe weg (`HeaderDetail.tag`). Das frühere Verhalten „gespeicherter Anbieter
  zeigt das knappste Konto“ (Variante A) ist verworfen. Titel heißen „Claude · Privat“
  (Anbieter semibold, Konto regular), im Kopf steht wie überall der Tarif, nie
  „Standardkonto“.
- **Kontonamen höchstens 24 Zeichen** (Sven, 27.11.2026): Die Grenze gilt bei der
  **Eingabe** (`AccountName.maxLength`, `AccountName.sanitized` in TokenStatsCore), angezeigt wird nie gekürzt. Damit braucht ein Name in jeder
  Größe höchstens zwei Titelzeilen. Ein Einwort-Name ab 15 Zeichen bricht im kleinen
  Widget in der letzten Stufe zeichenweise; dafür zeigt das Eingabefeld den Hinweis
  „mit Leerzeichen oder Bindestrich lesbarer“ (`AccountName.needsReadabilityHint`).
- Klick aufs Widget öffnet das Popover auf der passenden Seite und beim passenden
  Anbieter, über das URL-Schema `tokenstats://usage|limits?provider=…&period=…`.
- **Datenweg:** Die Erweiterung ist sandboxed, fragt keine Endpunkte ab, liest keine
  Zugangsdaten und öffnet kein `usage.sqlite`. Die App schreibt `widgets.json` in die App
  Group – Limits je Anbieter und die fertig gerechneten Zusammenfassungen je Zeitraum,
  einige Kilobyte – und stößt `reloadAllTimelines()` an. Ein neuer Limit-Stand lädt
  sofort neu, Verbrauchsänderungen allein höchstens alle 300 s (wie der Abfragetakt),
  damit das Neuladen nicht im 60-s-Takt des Log-Scans läuft. Ein Abruf ohne neuen Inhalt
  (nur `fetchedAt` neu, Reset-Zeit auf unter 60 s gleich) schreibt die Datei, lädt aber
  nicht neu: Das Budget von WidgetKit ist knapp, und ist es aufgebraucht, bleiben die
  Widgets stehen (`WidgetReload` in TokenStatsCore). Die iCloud-Übertragung folgt weiter
  jedem neuen Abruf, damit das iPhone „vor 2 Min.“ zeigt.
- **Timeline:** Einträge jetzt, dann im 15-Minuten-Raster für 6 h, dazu zu den
  Reset-Zeiten der Fenster, um lokale Mitternacht und zum Ende des Tages, den „Heute“
  abdeckt; danach `policy: .after(letzter Eintrag)` (`WidgetTimeline`). Jeder Eintrag zeigt
  den Stand zu seinem Zeitpunkt: Fenster mit vergangenem Reset stehen auf 0 % wie in der
  App, „Heute“ fällt nach dem Tageswechsel weg („Keine Einträge“), bis die App neu
  schreibt. So rücken Pace-Marke und „Reset in …“ weiter, ohne die App aufzuwecken.
  Ohne Datei zeigt das Widget „Token Stats öffnen“ statt Nullwerten.
- **App Group mit Team-ID-Präfix** (`<Team-ID>.de.mahype.TokenStats`, nicht `group.…`
  wie im Issue vorgeschlagen): Xcode verlangt für `group.`-Kennungen auf dem Mac ein
  Provisioning-Profil, und macOS lässt nur Apps desselben Teams an den Container –
  ad hoc signierte Builds bekommen „keine Berechtigung“. Die Kennung folgt darum der
  Signatur (`APP_GROUP` in project.yml, aus `DEVELOPMENT_TEAM`) und steht in der
  Info.plist von App und Erweiterung. Im Release ist das `2GA7DQ3P3Z.…`; `sign-sparkle.sh`
  signiert die App mit `--preserve-metadata=entitlements` nach, die App Group bleibt also
  erhalten. Debug-Builds signiert das Makefile mit einem vorhandenen
  Apple-Development-Zertifikat, sonst mit Developer ID Application, sonst ad hoc ohne
  Widget-Daten (laute Warnung bei `make build`/`run`/`test`). Ohne Team in der Info.plist
  gibt es keine App Group – kein stiller Rückfall auf die Release-Gruppe, sondern eine
  Meldung in der Konsole.
- **Debug getrennt vom Release:** Configuration Debug hat eigene Kennungen,
  `de.mahype.TokenStats.debug` und `de.mahype.TokenStats.debug.Widgets`, und die App Group
  `<Team-ID>.de.mahype.TokenStats.debug`. Sonst verdrängt jeder Worktree-Build die
  installierte App bei LaunchServices und pluginkit (gleiche Bundle-ID, anderer Pfad), und
  chronod kann die Widgets aus der falschen, womöglich ad hoc signierten Kopie laden. Release, iOS-Targets, URL-Schema
  `tokenstats://` und die Widget-`kind`-Kennungen bleiben gleich. Debug hat damit eigene
  UserDefaults (`de.mahype.TokenStats.debug`); `state.json` und `usage.sqlite` teilen sich
  Debug und Release weiter.
- **Gemeinsamer Kern `TokenStatsCore`** (lokales Swift-Paket): `Format`, `ProviderSnapshot`,
  `TokenCounts`/`PriceTable`, `UsagePeriod`/`UsageSummary`, Zustandsfarben, `MeterRow`,
  `DayChart`, die Widget-Views und die Demo-Werte. App und Erweiterung binden es statisch
  ein; die iOS-Fassung (Issue #11) soll dieselben Views nutzen.

### iOS-App (Issue #11, umgesetzt 26.10.2026)

„Darf ich noch?“ auch unterwegs: Das iPhone zeigt den Stand der Macs, es rechnet nichts
selbst und fragt keinen Anbieter ab – es hat weder Zugangsdaten noch Logs.

- **Datenweg CloudKit, private Datenbank:** Die Mac-App schreibt denselben
  `WidgetSnapshot` wie für die Widgets als Datensatz `Snapshot` je Mac (Zone `Snapshots`,
  Record-Name = zufällige Mac-Kennung aus den UserDefaults, Felder `machine`, `writtenAt`,
  `version`, `payload` als JSON). Eigene Zone statt Abfrage, weil `recordZoneChanges`
  keinen Index im CloudKit-Dashboard braucht und eine `CKRecordZoneSubscription` den
  stillen Push liefert. Übertragen wird im Takt der Widget-Timeline (neuer Limit-Stand
  sofort, Verbrauch allein alle 300 s) und bei jedem neuen Abruf, nie doppelt.
- **Standard aus:** Einstellung „Stand nach iCloud übertragen“ unter „iPhone“, damit
  „keine Cloud“ für Nutzer ohne iPhone weiter gilt. Ausgegraut, wenn der Build keine
  iCloud-Berechtigung trägt (Prüfung per `SecTaskCopyValueForEntitlement`, weil
  `CKContainer` sonst abbricht).
- **iCloud im Release immer, im Debug-Build auf Wunsch:** iCloud verlangt ein
  Provisioning-Profil, das als `embedded.provisionprofile` in die App kommt; der DMG-Weg ohne
  Store bleibt damit möglich. `make release` nimmt das Developer-ID-Profil „Mac Team Direct
  Provisioning Profile: de.mahype.TokenStats“ (Xcode-verwaltet, angelegt beim ersten
  Developer-ID-Export) und signiert die App danach mit `Config/TokenStats-iCloud.entitlements`
  neu (`Scripts/embed-icloud.sh`) – xcodebuild nimmt Xcode-verwaltete Profile bei manueller
  Signierung nicht an, automatische Signierung bräuchte einen registrierten Mac. `ICLOUD=0`
  baut ohne. `make build ICLOUD=1` braucht ein Development-Profil für die Debug-Kennung.
  Die Entitlements der App sind eingecheckt und über `TOKENSTATS_APP_ENTITLEMENTS` nur für
  die App umschaltbar, die Widget-Erweiterung behält ihre.
  Entschieden 17.12.2026: Es bleibt bei diesem Skript, kein von Hand angelegtes Profil im
  Portal (das wäre der Weg über die normale Xcode-Signierung).
- **CloudKit-Umgebung:** Developer-ID-Apps sprechen immer **Production** an. Production legt
  keine Record-Typen beim ersten Schreiben an; das Schema (`Config/CloudKit-Schema.ckdb`,
  Record-Typ `Snapshot`) muss in Development stehen und nach Production übernommen sein,
  bevor ein Release-Mac schreiben kann. Development-Builds (iOS aus Xcode) nutzen
  Development, TestFlight und App Store Production. Entschieden 17.12.2026: `Snapshot` geht nach
  Production, sobald es in Development steht und dort getestet ist. Die Übernahme geschieht
  im CloudKit-Dashboard („Deploy Schema Changes…“); `cktool` kann das Schema nur in
  Development einspielen und prüfen.
- **App:** Target `TokenStatsiOS` aus `TokenStatsCore`, TabView „Limits“ (Abschnitt je
  Mac, darin je Anbieter Kopf, Meter mit Pace-Marke, Extras) und „Verbrauch“ (Zeitraum,
  Anbieter, „Alle Macs“ zusammengerechnet plus Abschnitt je Mac, Tagesdiagramm, Modelle).
  Neben jedem Mac steht, wie alt der Stand ist. Pull-to-refresh und Nachladen beim
  Vordergrund; stiller Push lädt nach und stößt die Widgets an. `TOKENSTATS_DEMO=1`
  zeigt Demo-Werte zweier Macs (Simulator, Screenshots), `TOKENSTATS_TAB=usage` startet
  auf „Verbrauch“.
- **Widgets:** dieselben Quellen wie auf dem Mac (`Sources/TokenStatsWidgets`), Daten aus
  dem iCloud-Cache `machines.json` in der App Group `group.de.mahype.TokenStats` (iOS-üblich;
  auf dem Mac Team-ID-Präfix), gezeigt wird der zuletzt übertragene Mac mit Fußzeile
  „work · vor 12 Min.“. Sperrbildschirm: `accessoryCircular` (Gauge des knappsten Limits),
  `accessoryRectangular` (zwei Fenster mit Reset), `accessoryInline`.
- Mitteilungen bei 50/80/90 % bleiben v2-Thema; auf dem iPhone könnte sie der Push
  auslösen. Apple-Watch-Komplikation und Windows-Weg (WebDAV statt CloudKit) offen.

### Abkürzung, falls schnell ein Ergebnis gebraucht wird
Dasselbe Datenmodell als Skript unter **SwiftBar** — Stunden statt Wochenende, opfert
aber Mitteilungen, Pace-Marke, Verbrauchsseite und Account-Wechsel.

---

## 8. Roadmap

**v1 — Limits für Claude und Codex**
Menüleisten-Icon mit den drei Anzeige-Modi, Popover mit Tabs, Session/Woche/Modell-Limits,
Reset-Zeiten, 300-s-Cache mit Rate-Limit-Behandlung, Einstellungen für die Anzeige.

**v2 — Verbrauchsseite und Mitteilungen**
Umschalter `Limits · Verbrauch`, JSONL-Pipeline + SQLite-Aggregat, Tokens pro Tag und
Modell, API-Vergleichswert mit Preistabelle, Pace-Marke, Schwellen 50/80/90 %.

**v3 — Breite und Konten**
Gemini/Antigravity/Copilot/Cursor, Prepaid-Guthaben als echte Beträge,
Claude-Account-Wechsel, optional Verbrauchs-Sync über iCloud Drive zwischen mehreren Macs.

---

## 9. Offene Punkte

- ~~Codex-Endpunkt~~ und ~~Quelle der Claude-Zugangsdaten~~: geklärt, siehe §6.
- Claude-Guthaben (`/api/oauth/organizations/<org>/prepaid/credits`) ist in v1 noch nicht
  angebunden — zweiter rate-limitierter Aufruf, erst bei Bedarf.
- Ob Gemini-/Antigravity-Quotas ohne Umweg über die CLI-Caches abrufbar sind.
- Aktualisierungsweg der Preistabelle: vorerst mit dem App-Update
  (`Scripts/update-pricing.sh` erzeugt `Resources/pricing.json` aus LiteLLM, Stand im
  Dateikopf). Nachladen zur Laufzeit wäre eine zusätzliche Netzverbindung.
- Signierung/Notarisierung und Verteilweg (direktes `.app`, Homebrew Cask?).
- Widgets im Release noch nicht geprüft: Ob Notarisierung und Sparkle-Nachsignierung die
  Erweiterung mit App-Group-Entitlement durchwinken, zeigt erst das nächste `make release`.
- iCloud-Weg teilweise eingerichtet (17.12.2026): Container `iCloud.de.mahype.TokenStats`,
  iCloud-Capability und Developer-ID-Profil für `de.mahype.TokenStats` angelegt, Release-Build
  trägt die Berechtigung und startet. Offen: App Group `group.de.mahype.TokenStats` für die
  iOS-App (Developer-Portal), CloudKit-Schema in Development anlegen und nach Production
  übernehmen, Ende-zu-Ende-Test Mac → iPhone, TestFlight.
- Prüfen, ob eine bestehende App genügt, bevor gebaut wird: Claude Tracker,
  ClaudeUsageBar, claude-codex-limits, ClaudeMeter, Usagebar, SessionWatcher.
  Eigenbau lohnt vor allem wegen der Multi-Provider-Breite und der Verbrauchsseite.

---

## 10. Quellen

- claudebar — https://github.com/mryll/claudebar (Endpunkt, Token-Refresh, 60-s-Cache, Farbschwellen)
- codexbar — https://github.com/mryll/codexbar (Session, Woche, Code-Review, Credits)
- OAgents — https://github.com/TiniTinyTerminator/OAgents (24 Agents, Panel mit Tabs, Token-Historie, Multi-Machine-Sync)
- omarchy-ai-agents — https://github.com/cbrompton/omarchy-ai-agents (Pace-Formulierung, Opus/Sonnet-Zeilen, Account-Wechsel)
- omarchy-ai-usage-bar — https://github.com/gladimdim/omarchy-ai-usage-bar (Balken-Layout, Limit-Auswahl)
- omarchy-ai-usage — https://github.com/rodrigo-sntg/omarchy-ai-usage
- ai-usagebar — https://github.com/akitaonrails/ai-usagebar
- Omarchy-Handbuch: AI — https://omarchy.org/manual/ai/
- ccusage, Cost Modes — https://ccusage.com/guide/cost-modes
- ccost — https://github.com/cc-friend/ccost
- Claude Code Docs, Manage costs — https://code.claude.com/docs/en/costs
- Vergleichbare macOS-Apps: https://claudetracker.com/ · https://www.claudeusagebar.com/ · https://github.com/ArrivaRUS/claude-codex-limits · https://eddmann.com/ClaudeMeter/
