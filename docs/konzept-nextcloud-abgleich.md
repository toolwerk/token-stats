# Konzept: Geräteabgleich und Verbrauch pro Konto

Speicherorte: iCloud, Nextcloud, Google Drive. Stand 18.12.2026, mit Svens Entscheidungen vom 17.
und 18.12. Nur Konzept, noch nichts umgesetzt. Grundlage sind [SPEC.md](../SPEC.md) (vor allem §6
„Mehrere Konten je Anbieter“ und §7 „iOS-App“) und der Code auf `main` (`ed54a1b`). Alle Fragen
der ersten Fassung sind entschieden ([Abschnitt 12](#12-entscheidungen)). Wie sich die Umsetzung in
Issues aufteilt, steht in [Abschnitt 13](#13-vorschlag-aufteilung-in-issues).

## Kurzfassung

- **Drei gleichberechtigte Speicherorte:** iCloud, Nextcloud und Google Drive. Der Nutzer wählt
  frei. Alle drei transportieren dasselbe Datenformat und sind austauschbar.
- **Je Rechner ist genau ein Speicherort aktiv.** Rechner sehen sich, wenn sie denselben
  Speicherort und dasselbe Konto dort nutzen.
- Jeder Rechner schreibt **nur seinen eigenen Stand**: Tagessummen je Konto und Modell. Alle lesen
  alle Stände und rechnen selbst zusammen. Die Geräte-ID verhindert doppeltes Zählen.
- **Der Verbrauch lässt sich inzwischen einem Konto zuordnen.** SPEC §6 sagt noch, die Logs
  nennten kein Konto. Neuere Logs von Claude Code und Codex tun das (Abschnitt 2).
- **iCloud auf Windows und Linux geht,** hat aber die meisten Haken: Die Anmeldung gilt 30 Minuten
  oder zwei Wochen, und jede Antwort macht den alten Anmeldeschlüssel ungültig (Abschnitt 5). Es
  wird trotzdem angeboten, mit deutlichem Hinweis auf die Neuanmeldung etwa alle zwei Wochen.
- **Reihenfolge:** zuerst Mac und iPhone über iCloud. Nextcloud und Google Drive kommen auf allen
  Rechnern, auch auf dem Mac, erst mit dem gemeinsamen Rust-Kern, ebenso Windows und Linux
  überhaupt. Danach folgen beide Speicherorte auf dem iPhone, zuletzt der lokale Sync-Ordner.

## 1. Feste Entscheidungen

| Entscheidung (Sven) | Folge |
|---|---|
| iCloud, Nextcloud und Google Drive sind gleichberechtigt | Kein Speicherort ist vorausgewählt oder hervorgehoben |
| iCloud auch auf Windows und Linux, mit Apple-ID-Anmeldung im Browser | CloudKit Web Services, Container `iCloud.de.mahype.TokenStats`, private Datenbank, Datentyp `Snapshot`. Die frühere Zurückstellung ist aufgehoben |
| iCloud bleibt für Mac und iPhone | Der Weg aus Issue #11 und PR #10 bleibt und wird nur ergänzt |
| Je Rechner genau ein aktiver Speicherort | Abschnitt 4.3. Auf dem Mac bleibt die Übertragung für das iPhone eine eigene Option |
| iCloud auf Windows und Linux wird angeboten, trotz Neuanmeldung etwa alle zwei Wochen | Deutlicher Hinweis vor der Wahl und beim Ablauf (Abschnitte 5.2 und 8) |
| Google Drive über die toolwerk-Domain und ein eigenes Projekt-Konto | Kein privates Google-Konto (Abschnitt 7.3) |
| Nextcloud und Google Drive auch auf dem iPhone, nach den Rechnern | Abschnitt 9, Issue E1 in Abschnitt 13 |
| Windows und Linux erst mit dem gemeinsamen Rust-Kern | Keine Zwischenfassungen in C# und Python (Abschnitte 10 und 11) |
| Der Mac gleicht bis zum Rust-Kern nur über iCloud ab | Nextcloud und Google Drive kommen auch auf dem Mac erst mit dem Kern |
| Rückruf nach der iCloud-Anmeldung über ein eigenes App-Schema | Keine Weiterleitungsseite (Abschnitt 5.2) |
| Google Drive nutzt den versteckten App-Ordner | Berechtigung `drive.appdata` (Abschnitt 7.1) |
| Nextcloud zuerst per Anmeldung im Browser | App-Passwort von Hand nur als Ausweichweg (Abschnitt 6.1) |
| Kontoleiste auch auf der Seite „Verbrauch“, Vorgabe „Alle Konten“ | Abschnitt 2.4; SPEC §6 ändert sich an der Stelle |
| 92 Tage im übertragenen Stand | Kein Jahresrückblick über den Abgleich (Abschnitt 3.4) |
| Selbst vergebene Kontobezeichnungen bleiben lokal | Sie werden nie übertragen (Abschnitt 3.3) |
| Limits später abgleichen, nach dem Verbrauch | Der Stand enthält zunächst keine Limits; das Format lässt sie zu |
| Eigener Stichtag je Konto erst später | Vorerst gilt der eine Stichtag des anzeigenden Geräts |
| Lokaler Sync-Ordner kommt, als letzter Schritt | Abschnitt 6.4 |
| Kein S3 | Wird nicht weiter betrachtet |
| Kein Token-Stats-Konto, keine eigene Cloud, keine Telemetrie | Der Abgleich ist ab Werk aus und nutzt nur Speicher, den der Nutzer schon hat |

## 2. Verbrauch pro Konto

### 2.1 Was es heute gibt

| Anbieter | Tokens je Tag und Modell | Reichweite | Konto |
|---|---|---|---|
| Claude Code | ja, aus `projects/**/*.jsonl` | nur dieser Rechner | bisher alle Konten zusammen |
| Codex | ja, aus `sessions/` und `archived_sessions/` | nur dieser Rechner | bisher alle Konten zusammen |
| Antigravity | nein, nur Limits | – | eine Quelle je Rechner |
| Ollama Cloud | nein, nur Summen vom Server (24 h, 7 oder 30 Tage) | **ganzes Konto, alle Rechner** | eine Quelle je Rechner |

Der Abgleich gilt darum für **Claude Code und Codex**. Die Zahlen von Ollama umfassen schon
alle Rechner. Sie dürfen **nie** über Rechner addiert werden und kommen nicht in den Stand.
Antigravity hat keine Tokenzahlen. Das Format lässt weitere Anbieter zu.

Zusammengerechnet wird heute nur auf dem iPhone („Alle Macs“), und nur je Anbieter. Dabei gibt
es zwei Schwächen, die das neue Format behebt:

- Übertragen werden fertige Zeiträume statt Tage. War ein Mac drei Tage aus, zählt
  `CloudStore.mergedSummary` sein „Heute“ von vor drei Tagen zum heutigen dazu.
- Der Abrechnungsmonat nutzt den Stichtag des jeweiligen Macs. Bei verschiedenen Stichtagen
  werden verschiedene Zeiträume addiert.

### 2.2 Die Logs nennen jetzt ein Konto

Geprüft am 17.12.2026 auf einem Mac mit zwei Claude-Konten. Ausgewertet wurden nur Feldnamen,
Zählwerte und ob Kennungen übereinstimmen.

| Quelle | Feld | Befund |
|---|---|---|
| Claude, Sitzungsdatei | Zeile `type: "session-owner"` mit `accountUuid` und `organizationUuid` | Frühester Fund am 07.11.2026 mit Version 2.1.319. Dezember: 1.708 von 1.708 Dateien. Immer dasselbe Konto wie die Anmeldung im zugehörigen Ordner |
| Claude, Subagent (`<sitzung>/subagents/*.jsonl`) | kein eigenes Feld | Alle 741 Dateien aus Sitzungen mit Konto lassen sich über den Ordnernamen der Elternsitzung zuordnen |
| Codex, erste Zeile `session_meta` | `creator_account_id` | 16 von 16 Dateien, immer gleich der `account_id` aus `auth.json`. Nur mit **einem** Codex-Konto geprüft |

Die Felder sind undokumentiert und können wieder verschwinden. Windows und Linux sind noch
nicht geprüft.

### 2.3 Zuordnung

Regeln in dieser Reihenfolge:

1. **Konto steht im Log.** Bei Claude gilt die letzte `session-owner`-Zeile vor dem Ereignis,
   bei Codex `session_meta`. Der Stand wird mit dem Lese-Offset gespeichert, wie heute der
   `FileState` bei Codex.
2. **Subagent:** Konto der Elternsitzung.
3. **Kein Konto im Log,** aber der Log-Ordner (echter Pfad) gehört zu genau einem bekannten
   Konto: dieses Konto.
4. **Sonst „Nicht zugeordnet“.** Diese Tokens zählen in der Summe des Anbieters mit und
   erscheinen als eigene Zeile. Geraten wird nicht.

Das Aggregat `usage.sqlite` bekommt dafür die Spalte `account` im Schlüssel (Schema 3). Heute
verwirft ein Schemawechsel alles und liest neu ein. Das darf hier nicht passieren, weil das
Aggregat Tage enthalten kann, deren Logs schon gelöscht sind. Darum: neu einlesen, mit dem
alten Stand vergleichen und fehlende Tokens je Tag und Modell als „Nicht zugeordnet“
übernehmen.

### 2.4 Anzeige

| Oberfläche | Festlegung |
|---|---|
| **Mac, Windows** | Seite „Verbrauch“: unter den Anbieter-Tabs dieselbe Kontoleiste wie auf „Limits“, vorn „Alle Konten“. Dazu die Wahl „Alle Rechner“ oder „Dieser Rechner“, nur bei eingeschaltetem Abgleich |
| **Linux (GTK, Plasma)** | Gleiche Anordnung mit `FlowBox` bzw. `Flow`, wie bei den Konten auf „Limits“ |
| **iPhone** | „Alle Macs“ wird „Alle Rechner“, neuer Filter „Konto“ neben „Anbieter“, darunter wie bisher je Rechner ein Abschnitt |
| **Widget „Verbrauch“** | Zunächst unverändert: dieser Mac bzw. auf dem iPhone der zuletzt übertragene Mac |
| **CSV** | Exportiert die gewählte Ansicht; Konto und Rechner stehen in einer Kopfzeile |

- **Aufteilung je Rechner (optional):** ein eingeklappter Abschnitt „Rechner“ unter den
  Modellen, je Zeile Name, Tokens und Alter des Stands („büro-pc · 12,4 M · vor 3 Std.“).
- **Vorgabe:** „Alle Rechner“, sobald der Abgleich läuft, sonst wie heute.
- **Abo-Vergleich:** Ein Konto zählt **einmal**, egal auf wie vielen Rechnern es angemeldet
  ist. Bei gewähltem Konto gilt nur dessen Planpreis.
- **Geld:** Übertragen werden nur Tokens. Den API-Vergleichswert rechnet jedes Gerät mit
  seiner eigenen Preistabelle. Das iPhone braucht die Tabelle dafür im Bundle.
- **Ausgeblendete Konten** überträgt ein Rechner nicht. Beim Lesen blendet er sie auch aus den
  Daten anderer Rechner aus.
- **Fußnote** nennt den Umfang: „Tokenzahlen aus den Session-Logs von 3 Rechnern“.

- **Abrechnungsmonat:** Es gilt der eine Stichtag des anzeigenden Geräts, für alle Konten und alle
  Rechner. Ein eigener Stichtag je Konto kommt später.

Die Kontoleiste stand laut SPEC §6 bewusst nur auf „Limits“. Sven hat entschieden, dass sie auch
auf „Verbrauch“ kommt, mit „Alle Konten“ als Vorgabe (18.12.2026). Wie sie dort aussieht, legt der
Entwurf des Designers fest.

## 3. Gemeinsames Datenformat

### 3.1 Ein Stand je Gerät

Der Stand ist an jedem Speicherort dasselbe JSON, nur die Verpackung unterscheidet sich:

| Speicherort | Ein Gerät ist dort … |
|---|---|
| iCloud | ein Datensatz `Snapshot`, Name = `device.id`, JSON im neuen Feld `usage` |
| Nextcloud | eine Datei `geraet-<device.id>.json` im Zielordner |
| Google Drive | eine Datei `geraet-<device.id>.json` im App-Datenordner |

```json
{
  "format": "tokenstats-usage",
  "version": 1,
  "device": {
    "id": "6f1c2c0e-0000-4000-8000-000000000001",
    "host": "b1946ac92492d2347c6235b4d2611184",
    "name": "werkstatt",
    "platform": "macos",
    "app": "0.6.0",
    "timeZone": "Europe/Berlin"
  },
  "revision": 1841,
  "writtenAt": "2026-12-17T14:05:00Z",
  "from": "2026-09-17",
  "accounts": [
    { "key": "c:5d41402abc4b2a76b9719d911017c592", "kind": "claude", "plan": "max 20×" }
  ],
  "rows": [
    {
      "day": "2026-12-17", "kind": "claude",
      "account": "c:5d41402abc4b2a76b9719d911017c592",
      "model": "claude-opus-5",
      "input": 21000, "output": 4100,
      "cacheWrite5m": 0, "cacheWrite1h": 88000, "cacheRead": 420000
    }
  ]
}
```

- `rows` sind die Zeilen aus `usage.sqlite`, Cache getrennt wie überall. Fehlt `account`, gilt
  „Nicht zugeordnet“.
- `day` ist der Kalendertag auf dem jeweiligen Rechner. Addiert wird nach Datum, auch über
  Zeitzonen hinweg. Die Zeitzone steht nur zur Erklärung dabei.
- `plan` dient dem Abo-Vergleich für Konten, die auf dem lesenden Rechner nicht angemeldet sind.
- **Nicht enthalten:** Zugangsdaten, E-Mail-Adressen, Kontonamen, Projektnamen, Pfade, Prompts,
  Sitzungskennungen, Beträge und Limits.

**Größe:** Auf dem geprüften Mac fallen rund 4,5 Zeilen je Tag an. Mit 92 Tagen sind das etwa
60 bis 80 KB.

### 3.2 Gerätekennung

- `device.id` ist die zufällige Kennung, die der Mac für iCloud schon hat
  (`AppSettings.machineID`). Windows und Linux erzeugen genauso eine. Unter Linux teilen sich
  GTK und Plasma Kennung, Zähler und Sperrdatei in `~/.config/tokenstats/`, sonst zählte derselbe
  Rechner doppelt.
- `device.host` ist ein Hash aus der Rechnerkennung des Systems (macOS `IOPlatformUUID`,
  Windows `MachineGuid`, Linux `/etc/machine-id`) und dem Benutzernamen, mit festem Vorsatz.
  Das Original verlässt den Rechner nicht.

Der Hash löst zwei Fälle, in denen eine Zufallskennung allein falsch zählt:

| Fall | Erkennung | Verhalten |
|---|---|---|
| **App neu eingerichtet,** Kennung weg, alter Stand liegt noch da | Stand mit gleichem `host` | Alte Kennung übernehmen und weiterschreiben |
| **Umzug auf einen neuen Rechner** (Migrationsassistent, Backup), Kennung und Logs kopiert | Lokal gemerkter `host` passt nicht mehr | Neue Kennung. Die mitgebrachten Tagessummen werden als Ausgangsstand gemerkt und abgezogen, sie stehen schon im Stand des alten Rechners |

Finden sich trotzdem zwei Stände mit gleichem `host`, zählt nur der zuletzt geschriebene.

**Nicht erkennbar:** Wer Log-Ordner selbst zwischen Rechnern synchronisiert oder vor der ersten
Einrichtung kopiert, zählt doppelt. Das gehört als Satz in die Dokumentation.

### 3.3 Kontoschlüssel ohne Klartext

Der Schlüssel ist ein Hash, auf 32 Hex-Zeichen gekürzt:

- Claude: `SHA-256("tokenstats:konto:v1:claude:" + accountUuid + ":" + organizationUuid)`
- Codex: `SHA-256("tokenstats:konto:v1:codex:" + account_id)`

Auf jedem Rechner entsteht so derselbe Schlüssel, ohne dass etwas abgesprochen werden muss. Die
Organisation gehört dazu, weil derselbe Login ein eigenes Abo und einen Platz in einer Firma mit
getrennten Kontingenten haben kann. Die Kennungen sind lange Zufallswerte und lassen sich nicht
durchprobieren. Aus E-Mail-Adressen wird **kein** Hash gebildet, die wären erratbar. Wer die
Kennung eines Kontos schon kennt, kann allerdings prüfen, ob es im Stand vorkommt.

**Bezeichnung:** Ist das Konto auf dem lesenden Rechner angemeldet, gilt dessen Bezeichnung.
Sonst steht dort „Claude · weiteres Konto“, und der Nutzer vergibt mit dem Stift einen Namen.
Bezeichnungen bleiben **immer lokal** und werden nie übertragen (Sven, 18.12.2026).

### 3.4 Aufbewahren und Aufräumen

- Jeder Stand enthält **92 Tage** (entschieden). Das deckt alle heutigen Zeiträume samt
  Abrechnungsmonat ab.
  Ältere Tage bleiben lokal in `usage.sqlite`.
- Linux hält heute nur 31 Tage und kein Aggregat. Bis zum Rust-Kern ergänzt es den eigenen zuletzt
  geschriebenen Stand, statt ihn zu ersetzen.
- **Kein Rechner löscht von selbst fremde Stände.** Ein abgeschalteter Rechner fällt nach 92 Tagen
  von selbst aus allen Zeiträumen. In den Einstellungen lässt er sich mit „Entfernen“ löschen,
  mit Rückfrage, weil sein Verbrauch dann sofort aus den Summen verschwindet. Läuft er noch,
  schreibt er beim nächsten Abgleich wieder.

### 3.5 Versionen und Prüfung beim Lesen

- Neue, freiwillige Felder ändern die Version nicht; Unbekanntes wird ignoriert. Nur eine
  geänderte Bedeutung erhöht `version`.
- Ist ein Stand neuer als die App, zählt er nicht mit, und die Rechnerliste sagt: „Daten von
  büro-pc brauchen eine neuere Version von Token Stats.“
- Fremde Stände sind ungeprüfte Eingaben: höchstens 1 MB (mehr erlaubt ein CloudKit-Datensatz
  ohnehin nicht), keine negativen Zahlen, gültiges Datum, Namen nur als reiner Text (wichtig für
  GTK-Markup).
- Ist ein Stand unlesbar oder halb übertragen, gilt der letzte gute Stand aus dem lokalen
  Zwischenspeicher.

## 4. Speicherorte als austauschbare Anbieter

### 4.1 Gemeinsame Schnittstelle

Wie bei `UsageProvider` gilt: ein Protokoll, ein Modul je Speicherort. Rechenweg und Anzeige
wissen nicht, woher ein Stand kommt.

| Aufgabe | Bedeutung |
|---|---|
| Anmelden, Abmelden | Je Speicherort verschieden (Abschnitte 5 bis 7) |
| Auflisten | Geräte-IDs mit Änderungsmarke (ETag, `recordChangeTag`, Drive-`version`) |
| Lesen | Ein Stand, nur wenn sich die Marke geändert hat |
| Schreiben | Nur der eigene Stand |
| Entfernen | Eigener Stand, oder ein fremder auf ausdrücklichen Wunsch |

Fehler meldet jedes Modul in denselben fünf Arten: **Anmeldung nötig, kein Zugriff, Speicher voll,
später erneut, nicht erreichbar.** Texte und Wartezeiten sind damit überall gleich.

### 4.2 Vergleich

| | iCloud | Nextcloud | Google Drive |
|---|---|---|---|
| Anmeldung Mac | keine, nutzt die Apple-ID des Systems | Browser oder App-Passwort | Browser |
| Anmeldung Windows, Linux | Browser mit Apple-ID | Browser oder App-Passwort | Browser |
| Hält wie lange | Mac: dauerhaft. Sonst 30 Minuten oder 2 Wochen | bis zum Widerruf | bis zum Widerruf oder 6 Monate ohne Nutzung |
| iPhone | vorhanden (PR #10) | möglich, noch zu bauen | möglich, noch zu bauen |
| Zugriff der App | nur eigener Container | alle Dateien des Nextcloud-Kontos | nur eigener App-Ordner |
| Daten für den Nutzer sichtbar | nein | ja, normale Dateien | nein |
| Vorarbeit durch Sven | API-Token, Rückruf, Schema-Feld | keine | Google-Projekt, Startseite, Datenschutzerklärung |
| Größtes Risiko | Anmeldung läuft ab, alte Dokumentation | viele verschiedene Server | Vorgaben von Google |

### 4.3 Ein Speicherort aktiv oder mehrere?

**Entschieden: genau einer je Rechner.** Alle Rechner eines Nutzers sollten denselben wählen.

- Mehrere gleichzeitig brächten keine zusätzlichen Daten, aber mehrere Anmeldungen, Fehlerquellen
  und die Frage, welcher Stand neuer ist.
- **Ausnahme iPhone:** „Stand für das iPhone übertragen“ bleibt auf dem Mac eine eigene Option, auch
  wenn der Abgleich über Nextcloud oder Google Drive läuft. Der Mac schreibt dann zusätzlich nach
  iCloud, liest von dort aber nichts. Auf dem iPhone fehlen in dem Fall Windows und Linux.
- **Wechsel des Speicherorts:** Der neue bekommt sofort den vollen eigenen Stand. Die App fragt, ob
  die eigenen Daten am alten Ort gelöscht werden. Fremde Stände zieht sie nicht um; jeder Rechner
  wechselt selbst. Bis dahin fehlen die übrigen in der Summe, und die Rechnerliste zeigt das.

### 4.4 Doppelzählung vermeiden

Die Wahrheit liegt beim jeweiligen Rechner: Sein `usage.sqlite` gilt, jeder Speicherort enthält nur
Kopien. Beim Zusammenrechnen gilt immer:

1. Den eigenen Verbrauch lokal lesen, nie aus dem Speicherort.
2. Fremde Stände nach `device.id` gruppieren und je Gerät **genau einen** nehmen, den mit der
   höchsten `revision`. Der Zähler ist verlässlicher als die Uhrzeit, weil Uhren falsch gehen können.
3. Erst danach je Konto, Tag und Modell addieren.

Damit stimmt die Summe auch, wenn ein Gerät nach einem Wechsel an zwei Orten steht oder später doch
mehrere Speicherorte erlaubt werden.

**Zwei Stellen, an denen sonst doppelt gezählt würde:**

- `WidgetSnapshot.usage` muss der Verbrauch **dieses Macs** bleiben. Das iPhone addiert diese Werte
  über alle Macs. Stünde dort schon die Summe aller Rechner, käme ein Vielfaches heraus.
- In der Übergangszeit schreiben ältere Macs nur `payload`, neuere auch `usage`. Hat ein Datensatz
  `usage`, ignoriert das iPhone den Verbrauch aus `payload`. Sonst nimmt es ihn als „Nicht
  zugeordnet“, „Heute“ nur von einem Stand von heute.

### 4.5 Takt, Offline und Wiederholung

Gilt für alle drei:

| Vorgang | Wann |
|---|---|
| Schreiben | nur bei neuen Daten, höchstens alle 15 Minuten |
| Lesen | alle 15 Minuten und beim Öffnen der Seite „Verbrauch“, wenn der letzte Stand älter als 5 Minuten ist |
| „Jetzt abgleichen“ | sofort, außer während einer vom Server verlangten Pause |
| Nach Netzfehlern | nach 1, 5, 15, dann alle 60 Minuten; eine Vorgabe des Servers (`Retry-After`) geht vor |

Der Mac überträgt an iCloud weiter wie in PR #10, also auch öfter.

**Offline** braucht es keine Warteschlange: Jeder Stand ist vollständig, der nächste erfolgreiche
Versuch holt alles nach. Fremde Stände liegen lokal im Zwischenspeicher. Summen bleiben also
sichtbar, das Alter je Rechner steht dabei. Fehler beim Abgleich stören nie die Limits oder den
eigenen Verbrauch.

### 4.6 Zugangsdaten ablegen

| System | Ablage |
|---|---|
| macOS | Schlüsselbund, eigener Eintrag je Speicherort (Debug-Build mit eigenem Namen), ohne iCloud-Schlüsselbund |
| Windows | Anmeldeinformationsverwaltung, nur auf diesem Rechner. Ein Eintrag fasst höchstens 2.560 Byte; der Anmeldeschlüssel von Apple kann größer sein. Dann eine mit DPAPI für den Benutzer verschlüsselte Datei |
| Linux | Secret Service (GNOME Keyring, KWallet) über D-Bus. Ohne Secret Service lässt sich kein Speicherort einrichten; eine Klartextdatei als Ersatz gibt es nicht |

`CredentialManager.cs` und `providers.py` können bisher nur lesen. In den normalen Einstellungen
stehen nur Speicherort, Server, Benutzer und Ordner. Geheimnisse erscheinen nie in Logs,
Fehlermeldungen oder Befehlszeilen und gehen bei einer Weiterleitung nie an einen anderen Server.

## 5. iCloud

### 5.1 Mac und iPhone

Unverändert über CloudKit mit der Apple-ID des Systems. Der Datensatz `Snapshot` (Zone `Snapshots`)
behält `machine`, `writtenAt`, `version` und `payload` und bekommt das freiwillige Feld `usage`
(Bytes) mit dem Stand aus Abschnitt 3. Das Feld muss einmal in die Production-Umgebung übernommen
werden. PR #10 muss darauf nicht warten. Neu ist, dass der Mac die Datensätze anderer Rechner auch
**liest**.

Windows und Linux schreiben denselben Datentyp, zunächst ohne `payload`. Ältere iOS-Versionen
überspringen solche Datensätze.

### 5.2 Windows und Linux: CloudKit Web Services

Apple bietet dieselbe Datenbank über HTTPS an ([Apple-Doku][ck]). Nötig sind zwei Schlüssel:

| Schlüssel | Was er ist | Woher |
|---|---|---|
| **API-Token** | Kennung der App für den Container, je Umgebung einer | Sven legt ihn in der CloudKit Console an |
| **Web-Auth-Token** | Anmeldung des Nutzers, öffnet dessen private Datenbank | entsteht bei der Apple-ID-Anmeldung |

Der API-Token steckt in jeder ausgelieferten App und lässt sich auslesen, er ist also kein
Geheimnis. An private Daten kommt man damit allein nicht. Trotzdem gehört er nicht ins öffentliche
Repo, sondern kommt beim Release-Build dazu. Weil er auch die **öffentliche** Datenbank des
Containers erreicht, müssen dort die Schreibrechte für Nutzer abgeschaltet sein. Der
Server-zu-Server-Schlüssel scheidet aus, er öffnet nur die öffentliche Datenbank.

**Anmeldung:**

1. Die App ruft `users/current` nur mit dem API-Token auf. Apple antwortet mit
   `AUTHENTICATION_REQUIRED` und einer `redirectURL`.
2. Die App öffnet diese Adresse im Standardbrowser. Der Nutzer meldet sich bei Apple an. Token Stats
   sieht weder Apple-ID noch Passwort.
3. Apple leitet an die beim API-Token hinterlegte Rückruf-Adresse weiter und hängt `ckWebAuthToken` an.
4. Die App prüft den Token mit `users/current`, legt ihn sicher ab und gleicht ab.

**Rückruf in die App.** Eine Adresse wie `http://127.0.0.1:…` nimmt die CloudKit Console laut einem
[anderen Projekt][jst] nicht an. Erlaubt sind `https://` und das Schema `cloudkit-<container>://`:

| Weg | Dafür | Dagegen |
|---|---|---|
| **A: eigenes Schema** `cloudkit-icloud.de.mahype.tokenstats://` | Kein fremder Server beteiligt | Muss auf Windows (Registry) und Linux (`.desktop`-Datei) eingetragen werden; ein anderes Programm könnte es ebenfalls beanspruchen |
| **B: kleine HTTPS-Seite,** die an `127.0.0.1` weiterleitet | Keine Registrierung; das genannte Projekt ging nach A diesen Weg | Der Token läuft über eine Webseite, die dauerhaft erreichbar sein muss. GitHub Pages wäre vorhanden |

**Entschieden: A** (Sven, 18.12.2026), weil so nur Apple und die App beteiligt sind. Ein eingebettetes Browserfenster
scheidet aus: Es bräuchte eine Browser-Komponente je System, und niemand sollte seine Apple-ID in
ein App-Fenster tippen. Für den Rückruf gilt: nur annehmen, solange eine selbst gestartete
Anmeldung läuft (10 Minuten), nur einmal. Vor dem ersten Schreiben zeigt die App die gefundenen
Rechner und fragt nach. Sonst könnte ein fremder Rückruf die Daten in ein fremdes iCloud lenken.

**Gültigkeit und Erneuerung:**

- Der Token gilt **30 Minuten**, mit „Angemeldet bleiben“ auf Apples Seite **zwei Wochen**. Die App
  kann das nicht beeinflussen, nur darauf hinweisen.
- **Jeder Token gilt für genau eine Anfrage.** Jede Antwort bringt einen neuen, der alte ist sofort
  ungültig. Laut einem [Erfahrungsbericht][gains] gilt das auch für Fehlerantworten.
- Ob die zwei Wochen mit jeder Nutzung neu beginnen, steht nicht in der Doku. Geplant wird mit dem
  ungünstigen Fall: **Neuanmeldung etwa alle zwei Wochen auf jedem Rechner.** iCloud wird auf Windows
  und Linux trotzdem angeboten (Sven, 17.12.2026). Der Probelauf zeigt, ob es in der Praxis seltener
  ist; danach richtet sich nur noch der Wortlaut des Hinweises.
- **Hinweis:** Vor der Wahl steht der Satz aus Abschnitt 8.2. Zwei Tage vor dem Ablauf und danach
  steht „Bei iCloud neu anmelden“ in den Einstellungen und auf der Seite „Verbrauch“.

Daraus folgt für die App: Anfragen streng nacheinander, unter Linux mit einer Sperre über GTK und
Plasma hinweg. Jeden neuen Token sofort speichern, bevor die Antwort verarbeitet wird. Geht eine
Antwort unterwegs verloren, ist die Anmeldung vermutlich weg. Dann keine Wiederholung, sondern
„Bei iCloud neu anmelden“.

### 5.3 Fehlerfälle (Web Services)

| Antwort | Bedeutung | Verhalten |
|---|---|---|
| 421 `AUTHENTICATION_REQUIRED`, 401 `AUTHENTICATION_FAILED` | Anmeldung abgelaufen | „Bei iCloud neu anmelden“, bis dahin keine Anfragen |
| 403 `ACCESS_DENIED` | Kein Zugriff | Anhalten, Hinweis |
| 413 `QUOTA_EXCEEDED` | iCloud-Speicher voll | „iCloud-Speicher ist voll.“ Lesen geht weiter |
| 429 `THROTTLED`, 503 `TRY_AGAIN_LATER` | Überlastet | Pause nach `retryAfter` |
| 404 `ZONE_NOT_FOUND` | Noch kein Gerät hat geschrieben | Zone anlegen, dann schreiben |
| 409 `CONFLICT` | Datensatz inzwischen geändert | Eigenen Datensatz lesen, Zähler darüber setzen, einmal neu schreiben |

### 5.4 Risiken

- **Häufiges Neuanmelden,** siehe oben. Bewusst in Kauf genommen, mit Hinweis.
- **Alte Dokumentation:** Die Referenz liegt in Apples Archiv, die Seite zur Anmeldung ist von 2016.
  Der Dienst läuft, aber Änderungen kündigt Apple womöglich nicht an.
- **Erweiterter Datenschutz:** Wer ihn für iCloud eingeschaltet hat, hat den Webzugriff auf iCloud ab
  Werk aus. Ob das auch CloudKit Web Services sperrt, ist zu prüfen, ebenso verwaltete Apple-IDs.
- **Bindung an Svens Entwicklerkonto:** Wer aus dem Quelltext baut, braucht einen eigenen Container
  und API-Token oder nimmt einen anderen Speicherort.

## 6. Nextcloud (WebDAV)

### 6.1 Anmeldung

Zwei Wege, beide enden mit einem eigenen App-Passwort je Rechner:

- **Im Browser ([Login Flow v2][login]), der erste Weg (entschieden):** Der Nutzer gibt nur die
  Serveradresse ein und bestätigt im Browser. Nextcloud liefert Anmeldename und App-Passwort. Das
  passt zu den anderen beiden Speicherorten und klappt auch mit Zwei-Faktor-Anmeldung. Die App fragt
  das Ergebnis ab, ein Rückruf ist nicht nötig.
- **Von Hand:** Server, Benutzername, App-Passwort. Ausweichweg, wenn der Browser-Weg scheitert.

Beim Trennen kann die App ihr App-Passwort auf dem Server löschen.

### 6.2 Ablauf

1. **Adresse säubern:** `cloud.example.de` wird zu `https://cloud.example.de`. Unterordner bleiben.
   Eine eingefügte Adresse aus dem Browser oder die WebDAV-Adresse wird auf den Server gekürzt.
   `http://` wird abgelehnt.
2. **Server prüfen:** `GET /status.php` erkennt Nextcloud und Wartungsmodus.
3. **Benutzer-ID holen:** `GET /ocs/v1.php/cloud/user` mit `OCS-APIRequest: true`. Die ID kann vom
   Anmeldenamen abweichen, etwa bei Anmeldung per E-Mail, und nur sie stimmt in der WebDAV-Adresse.
4. **Ordner anlegen:** `MKCOL` unter `/remote.php/dav/files/<Benutzer-ID>/`, Ebene für Ebene. Ist der
   Ordner schon da, ist das kein Fehler.
5. **Lesen:** `PROPFIND` mit `Depth: 1`, danach `GET` nur für Dateien mit neuem ETag.
6. **Schreiben:** `PUT` nur auf die eigene Datei, mit `If-Match` bzw. beim ersten Mal
   `If-None-Match: *`.

Nextcloud hebt beim Überschreiben alte Versionen auf. Mit dem Takt aus Abschnitt 4.5 und der
[üblichen Ausdünnung][versionen] bleiben je Gerät grob 60 bis 100 Versionen, also einige Megabyte.

Ein App-Passwort öffnet alle Dateien des Nextcloud-Kontos, nicht nur den Zielordner. Wer das nicht
will, legt einen eigenen Nextcloud-Benutzer an.

### 6.3 Fehlerfälle

| Fall | Erkennung | Anzeige | Verhalten |
|---|---|---|---|
| Falsche Zugangsdaten | 401 | „Anmeldung abgelehnt. App-Passwort prüfen.“ | **Sofort anhalten,** kein neuer Versuch bis zur Änderung. Sonst [bremst oder sperrt][bruteforce] Nextcloud die IP-Adresse |
| Kein Zugriff | 403 | „Kein Schreibrecht im Ordner „…“.“ | Anhalten bis zur Änderung |
| Zertifikat ungültig | TLS-Fehler | „Das Zertifikat von … ist ungültig.“ | Keine Ausnahme per Knopf. Eigene Zertifikate gehören in den Speicher des Systems |
| Keine Nextcloud | `status.php` fehlt | „Unter dieser Adresse antwortet keine Nextcloud.“ | Nur bei der Einrichtung |
| Ordner fehlt | 404, 409 | keine | Neu anlegen und eigene Datei schreiben. Fremde Stände bleiben aus dem Zwischenspeicher sichtbar, bis wieder eine Liste gelesen wurde |
| Speicher voll | 507 | „Nextcloud-Speicher ist voll.“ | Lesen geht weiter, Schreiben stündlich versuchen |
| Datei inzwischen geändert | 412 | keine | Eigene Datei lesen, Zähler darüber setzen, einmal neu schreiben |
| Gesperrt, überlastet, Wartung | 423, 429, 503 | erst nach 24 Stunden | `Retry-After` beachten, sonst wie Abschnitt 4.5 |
| Offline, Server nicht erreichbar | Netzfehler | Alter des Stands | Siehe Abschnitt 4.5 |

### 6.4 Variante: lokaler Sync-Ordner

Die App schreibt dieselben Dateien in einen Ordner, den der Nextcloud-Client oder Syncthing
abgleicht.

| Dafür | Dagegen |
|---|---|
| Keine Zugangsdaten, kein Netzcode | Der Nutzer braucht den Client auf jedem Rechner |
| Geht mit Syncthing und anderen Diensten | Die App sieht nicht, ob der Abgleich wirklich läuft |
| Mischbetrieb klappt: Rechner A per WebDAV, Rechner B per Ordner, gleiche Dateien | Dateien „nur online“ müssen erst geladen werden; Konfliktkopien muss die App übergehen |

**Entschieden:** Der Sync-Ordner kommt, als letzter Schritt (Sven, 18.12.2026). Der Ordnerzugriff
entsteht für die Tests ohnehin zuerst und wird dann freigeschaltet. In den Einstellungen ist er ein
weiterer Eintrag bei „Speicherort“ mit einem Feld „Ordner“.

## 7. Google Drive

### 7.1 Berechtigung

| | `drive.appdata` | `drive.file` |
|---|---|---|
| Zugriff | Nur ein versteckter Ordner dieser App | Nur Dateien, die die App angelegt oder der Nutzer ihr geöffnet hat |
| Für den Nutzer sichtbar | nein | ja |
| Kann versehentlich verschoben oder geteilt werden | nein | ja |
| Einstufung bei Google | nicht sensibel | nicht sensibel |

**Entschieden: `drive.appdata`** (Sven, 18.12.2026; [Google-Doku][appdata]). Die App sieht damit keine einzige andere
Datei. Trennt der Nutzer die App in seinen Drive-Einstellungen, löscht Google den Ordner. Das ist
unkritisch, weil jeder Rechner seinen Stand neu schreiben kann.

### 7.2 Anmeldung

Standard-OAuth für Desktop-Apps ([Google-Doku][gnative]): Systembrowser, Rückruf an
`http://127.0.0.1:<freier Port>`, PKCE und `state`. Anders als bei Apple ist dieser lokale Rückruf
ausdrücklich vorgesehen. Die App bekommt ein kurzlebiges Zugriffstoken und ein Refresh-Token; nur
das Refresh-Token wird gespeichert.

- Es gilt bis zum Widerruf, verfällt aber nach sechs Monaten ohne Nutzung.
- Je Google-Konto und App-Kennung sind 100 Refresh-Tokens möglich, danach verfällt das älteste.
- Das „Client Secret“ einer Desktop-App ist laut Google nicht geheim zu halten. Es kommt wie der
  API-Token von Apple erst beim Release-Build dazu.
- Firmenkonten können den Zugriff durch ihre Verwaltung gesperrt haben.

### 7.3 App-Prüfung durch Google

- Die **große Prüfung** für sensible Daten ist **nicht nötig**, beide Berechtigungen sind nicht
  sensibel ([Google][gverify]).
- Damit Name und Logo im Anmeldefenster stehen, verlangt Google eine **Markenprüfung**, nach eigener
  Angabe meist in zwei bis drei Werktagen. Nötig sind eine Startseite auf einer eigenen, bestätigten
  Domain und eine Datenschutzerklärung. Beides kommt auf die **toolwerk-Domain**.
- Das Google-Projekt gehört einem **eigenen Projekt-Konto**, keinem privaten (Sven, 17.12.2026). So
  hängt der Speicherort nicht an einer Person, und die Zugangsdaten lassen sich weitergeben.
- Das Google-Projekt muss **veröffentlicht** sein. Im Testmodus sind nur 100 eingetragene Nutzer
  erlaubt, und Refresh-Tokens verfallen nach sieben Tagen.

### 7.4 Ablauf und Fehler

Auflisten mit `files.list` (`spaces=appDataFolder`), dann Lesen, Anlegen und Ändern über die
Datei-ID. Drive erlaubt mehrere Dateien mit gleichem Namen. Entstehen doppelte, gilt die höchste
`revision`, und der Besitzer löscht seine überzähligen.

| Antwort | Verhalten |
|---|---|
| 401 | Zugriffstoken einmal erneuern, dann wiederholen |
| `invalid_grant` beim Erneuern | „Bei Google neu anmelden“, bis dahin keine Anfragen |
| 403 Speicher voll | „Google-Speicher ist voll.“ Lesen geht weiter |
| 403 durch Verwaltung gesperrt | „Deine Organisation erlaubt den Zugriff nicht.“ Anhalten |
| 403 oder 429 Anfragelimit, 5xx | Wartezeit nach Abschnitt 4.5 |

## 8. Einstellungsseite

Neuer Abschnitt **„Abgleich“**. Der Designer räumt die Seite gerade auf, darum legt dieses Konzept
nur Felder, Zustände und Texte fest. Es folgt
[`docs/formulare.md`](https://github.com/toolwerk/toolwerk-ui/blob/main/docs/formulare.md) aus
toolwerk-ui: erst wählen, dann nur die passenden Felder, Seltenes unter „Erweitert“. Umgesetzt wird
erst nach freigegebenem Entwurf.

### 8.1 Feldplan

| Feld | Stufe | Auslöser | Vorausgefüllt aus | Standardwert | Ausweichweg | Pflicht |
|---|---|---|---|---|---|---|
| Speicherort | 1 | – | – | Aus | – | Pflicht |
| Server | 2 | Nextcloud gewählt | – | – | – | Pflicht |
| Benutzername | 2 | Nextcloud, „Von Hand anmelden“ | – | – | – | Pflicht |
| App-Passwort | 2 | wie Benutzername | – | – | – | Pflicht |
| Ordner | E | Nextcloud gewählt | – | `Token Stats` | – | Pflicht (vorgewählt) |
| Name dieses Rechners | E | Speicherort gewählt | Systemname | Systemname | frei eintippen | Pflicht (vorgewählt) |
| Stand für das iPhone übertragen | E | nur Mac, Nextcloud oder Google Drive gewählt | bisherige Einstellung | aus | – | optional |

| Feld | Typ | Prüfung | Hilfetext |
|---|---|---|---|
| Speicherort | Radiogruppe: Aus, iCloud, Nextcloud, Google Drive | – | „Gleicht den Verbrauch deiner Rechner ab.“ |
| Server | Textfeld | gültige Adresse, nur HTTPS, Nextcloud antwortet | keiner, Platzhalter `cloud.example.de` |
| Benutzername | Textfeld | nicht leer | keiner |
| App-Passwort | Passwortfeld | nicht leer, Anmeldung gelingt | „In Nextcloud unter Sicherheit erstellen.“ |
| Ordner | Textfeld | nicht leer, kein `..`, beschreibbar | keiner |
| Name dieses Rechners | Textfeld | 1 bis 40 Zeichen | „So heißt er auf deinen anderen Geräten.“ |
| Stand für das iPhone übertragen | Checkbox | iCloud verfügbar | keiner |

„Von Hand anmelden“ erscheint erst, wenn die Anmeldung im Browser scheitert oder abgebrochen wird.

### 8.2 Primäraktion je Speicherort

| Speicherort | Knopf | Möglich, sobald | Danach |
|---|---|---|---|
| iCloud, Mac | „Verbinden“ | iCloud im System angemeldet ist und der Build iCloud enthält | Sofort verbunden |
| iCloud, Windows und Linux | „Bei Apple anmelden“ | gewählt. Satz darüber: „Etwa alle zwei Wochen neu anmelden. Auf Apples Seite „Angemeldet bleiben“ ankreuzen.“ | Browser, dann Bestätigung in der App |
| Nextcloud | „Im Browser anmelden“, von Hand „Verbinden“ | der Server eingetragen ist, von Hand alle drei Felder | Browser bzw. sofort |
| Google Drive | „Bei Google anmelden“ | gewählt | Browser, dann verbunden |

- Ist die Aktion noch nicht möglich, steht links der Grund („Server eintragen.“).
- Gespeichert wird erst nach erfolgreicher Prüfung. Bis dahin bleibt der alte Speicherort aktiv.
- Während der Browser offen ist: „Warte auf Anmeldung im Browser …“ mit „Abbrechen“.
- Bei einem Fehler bleiben die Eingaben stehen, der Satz steht am betroffenen Feld. Wird der Server
  geändert, muss das App-Passwort neu eingegeben werden, damit es nie an einen anderen Server geht.

### 8.3 Nach dem Verbinden

- Eine Zeile „Nextcloud · cloud.example.de · vor 4 Min.“ mit „Jetzt abgleichen“, „Ändern“ und
  „Trennen“, bei Fehlern der passende Satz und „Neu anmelden“.
- Läuft die iCloud-Anmeldung auf Windows oder Linux ab, steht das zwei Tage vorher und danach auch
  klein auf der Seite „Verbrauch“. Sonst merkt es niemand.
- Darunter die **Rechner**: Name, System, Alter des Stands, bei fremden Rechnern „Entfernen“.
- **„Trennen“** löscht die gespeicherte Anmeldung. Die Rückfrage hat eine Checkbox „Daten dieses
  Rechners dort löschen“, nicht angehakt.

Linux hat noch keine Einstellungsseite. Sie ist Teil von mahype/token-stats#29 und
**Voraussetzung** für den Abgleich unter Linux.

## 9. iPhone

Nextcloud und Google Drive kommen auch auf das iPhone, aber **nach den Rechnern** (Sven,
17.12.2026). Bis dahin liest das iPhone nur iCloud. Wer alle Rechner mit iCloud verbindet, sieht
dort auch Windows und Linux.

Die iOS-App braucht dafür eine eigene Anmeldung je Speicherort und die beiden Module in Swift, weil
sie den Rust-Kern nicht nutzt. Auch auf dem iPhone ist genau ein Speicherort aktiv.

## 10. Einordnung zum Rust-Kern

Der gemeinsame Kern ist in mahype/token-stats#25 bis #31 geplant (altes, archiviertes Repo).
Begonnen ist er noch nicht. Für den Abgleich heißt das:

| Im Kern | Plattformspezifisch |
|---|---|
| Kontozuordnung und Aggregat (gehört zu #26) | Geheimnisse lesen und schreiben |
| Datenformat, Prüfung, Kontoschlüssel, `host`-Hash | Rechnerkennung und Rechnername auslesen |
| Zusammenrechnen, Auswahl je `device.id` | Browser öffnen, App-Schema eintragen, Rückruf an den Kern geben |
| Module für Nextcloud, Google Drive und CloudKit Web Services | CloudKit auf Mac und iPhone (Swift) |
| Takt, Wartezeiten, Fehlerarten und Texte | Einstellungsseite und Anzeige |

- Geheimnisse reicht die Plattform je Aufruf hinein. Neue Tokens von Apple gibt der Kern sofort
  zurück, damit sie gespeichert sind, bevor es weitergeht.
- Das iPhone nutzt den Kern laut #31 nicht. **Format und Rechenweg gibt es darum zweimal,** in Rust
  und in `TokenStatsCore` (Swift). Gemeinsame Testdaten (#24) halten beide gleich.
- **Reihenfolge (entschieden):** Zuordnung, Format und CloudKit zuerst in Swift, weil Mac und iPhone
  sie in jedem Fall brauchen. Windows und Linux bekommen den Abgleich erst mit dem Kern, nach #25 und
  #26. Die drei Netzmodule entstehen dort einmal; Zwischenfassungen in C# und Python gibt es nicht.
- Der Mac nutzt für Nextcloud und Google Drive dieselben Module aus dem Kern. Bis dahin gleicht er
  nur über iCloud ab (von Sven bestätigt, 18.12.2026).

## 11. Umsetzung und Tests

### 11.1 Schritte

Die Schritte stehen als Vorschlag für Issues in
[Abschnitt 13](#13-vorschlag-aufteilung-in-issues). Die Reihenfolge der Speicherorte folgt der
Technik und ist keine Rangfolge.

Mit der Umsetzung ändern sich auch SPEC §1 („keine Cloud“), §6 („Verbrauch je Anbieter, nicht je
Konto“) und §7, die README sowie in CLAUDE.md die Regel „ausschließlich Anbieter-Endpunkte
kontaktieren“. Sie gilt weiter für die Zugangsdaten der Anbieter; neu dazu kommt der Speicherort, den
der Nutzer selbst wählt.

### 11.2 Tests

- **Zuordnung:** Konto im Log, Kontowechsel in einer Datei, Subagent, altes Log ohne Konto, geteilter
  Ordner, Zeile erst halb geschrieben. Die Summe je Anbieter bleibt gleich wie vorher.
- **Schemawechsel:** Tage ohne Logs bleiben erhalten, nichts zählt doppelt.
- **Zusammenrechnen:** gleiches Gerät an zwei Speicherorten, alter `payload` neben `usage`, gleicher
  `host`, Umzug, Wechsel des Speicherorts, Zeitzonen, Monatsende, veralteter Stand bei „Heute“.
- **Format:** dieselben Testdateien in Swift und Rust, dazu defekte, zu große und neuere Dateien.
- **Alle Speicherorte** bestehen dieselbe Testreihe gegen nachgebaute Server: anlegen, lesen, ändern,
  entfernen, jede Fehlerart. Nach „Anmeldung nötig“ genau **keine** weitere Anfrage.
- **iCloud im Web:** jede Antwort wechselt den Token, zwei Prozesse gleichzeitig, Absturz vor und nach
  dem Speichern, fremder oder doppelter Rückruf.
- **Google:** falscher `state`, belegter Port, widerrufene Anmeldung, doppelte Dateinamen.
- **Nextcloud:** ein Lauf gegen eine echte Nextcloud im Container.
- **Datenschutz:** Ein Test sucht im erzeugten Stand nach E-Mail, Kontoname, Kontokennung und
  Home-Pfad und schlägt bei einem Treffer fehl. Ein zweiter sucht in den Logs nach Tokens.
- **Geräte:** Mac, Windows und Linux gemeinsam an jedem Speicherort, Rechner einen Tag aus, Netz weg.
- Testdaten und Bilder nur mit erfundenen Werten (`DemoData`, `DemoAccounts`).

## 12. Entscheidungen

Alle 14 Fragen der ersten Fassung sind entschieden, jeweils wie empfohlen. Offen ist keine mehr.

| # | Frage | Entscheidung (Sven) | Am |
|---|---|---|---|
| 1 | Genau ein aktiver Speicherort je Rechner, plus die iPhone-Übertragung auf dem Mac? | Ja, genau einer | 17.12. |
| 2 | iCloud auf Windows und Linux anbieten, auch wenn man sich alle zwei Wochen neu anmelden muss? | Ja, mit deutlichem Hinweis | 17.12. |
| 3 | Rückruf von Apple über ein eigenes App-Schema oder über eine Weiterleitungsseite? | App-Schema | 18.12. |
| 4 | Google Drive mit verstecktem App-Ordner oder sichtbarem Ordner? | Versteckter App-Ordner | 18.12. |
| 5 | Domain und Google-Konto für Google Drive? | toolwerk-Domain und eigenes Projekt-Konto, kein privates | 17.12. |
| 6 | Nextcloud zuerst mit Anmeldung im Browser? | Ja, App-Passwort von Hand nur als Ausweichweg | 18.12. |
| 7 | Nextcloud und Google Drive auch auf das iPhone? | Ja, nach den Rechnern | 17.12. |
| 8 | Netzmodule erst mit dem Rust-Kern? | Ja. Windows und Linux kommen erst mit dem Kern, Nextcloud und Google Drive auch auf dem Mac | 17. und 18.12. |
| 9 | Später auch die Limits abgleichen? | Ja, nach dem Verbrauch | 18.12. |
| 10 | Kontoleiste auch auf „Verbrauch“? | Ja, mit „Alle Konten“ als Vorgabe | 18.12. |
| 11 | Reichen 92 Tage im Stand? | Ja | 18.12. |
| 12 | Selbst vergebene Kontobezeichnungen übertragen? | Nein, nur lokal | 18.12. |
| 13 | Lokalen Sync-Ordner anbieten? | Ja, als letzter Schritt | 18.12. |
| 14 | Eigener Stichtag je Konto? | Erst später | 18.12. |

Zwei technische Punkte klären sich erst in der Arbeit und brauchen keine Entscheidung vorab: ob die
Konto-Felder auch in den Logs unter Windows und Linux stehen (Issue A1) und wie lange die
iCloud-Anmeldung im Web tatsächlich hält (Issue A2).

## 13. Vorschlag: Aufteilung in Issues

Angelegt wird erst nach Svens OK. **Sichtbar** heißt: Der Schritt ändert etwas, das Nutzer sehen.
Solche Schritte brauchen vorher einen freigegebenen Entwurf des Designers.

### 13.1 Sofort, ohne Rust-Kern

| Nr. | Issue | Plattform | Sichtbar | Braucht |
|---|---|---|---|---|
| A1 | Logs auf Windows, Linux und mit zwei Codex-Konten prüfen | alle | nein | – |
| A2 | Probelauf iCloud im Web: Rückruf über App-Schema, Dauer der Anmeldung über drei Wochen, verlorene Antwort, Erweiterter Datenschutz | Windows, Linux | nein | API-Token von Sven |
| A3 | Google: Projekt-Konto, Projekt, Startseite und Datenschutzerklärung auf der toolwerk-Domain, Markenprüfung | Sven | nur die Webseite | – |
| D1 | **Entwurf** „Verbrauch pro Konto“: Kontoleiste, „Alle Rechner“, Abschnitt „Rechner“, iPhone | Designer | – | – |
| D2 | **Entwurf** Einstellungen „Abgleich“: Speicherort, Anmeldung, Hinweis auf die Neuanmeldung, Rechnerliste | Designer | – | – |
| B1 | Kontozuordnung im Aggregat, Schema 3 ohne Verlust alter Tage | Mac | nein | A1 hilft, ist aber nicht nötig |
| B2 | Verbrauch pro Konto anzeigen, CSV, Fußnote | Mac | **ja** | B1, D1 |
| B3 | Datenformat, Zusammenrechnen, Ordnerzugriff für Tests, gemeinsame Testdaten | `TokenStatsCore` | nein | B1 |
| B4 | iCloud: Feld `usage` schreiben, andere Macs lesen, „Alle Rechner“ und Rechnerliste | Mac | **ja** | B3, D1, D2, Schema-Feld in Production |
| B5 | „Alle Rechner“, Filter „Konto“, Preistabelle im Bundle | iPhone | **ja** | B4, D1 |

**Zuerst:** A1, A2, A3 und D1 nebeneinander, dazu B1. A2 und A3 haben die längsten Wartezeiten
(drei Wochen Beobachtung, Prüfung durch Google) und bremsen sonst später. B1 ändert nichts
Sichtbares und kann darum ohne Entwurf beginnen. Danach B2, dann B3, B4, B5 in dieser Folge.

### 13.2 Mit dem Rust-Kern

Voraussetzung sind mahype/token-stats#25 und #26. Die Issues dort liegen im alten, archivierten
Repo und müssten für toolwerk/token-stats neu angelegt werden.

| Nr. | Issue | Plattform | Sichtbar | Braucht |
|---|---|---|---|---|
| C1 | Kontozuordnung, Format und Zusammenrechnen im Kern, gleiche Testdaten wie Swift | Rust-Kern | nein | #25, #26, B3 |
| C2 | Verbrauch pro Konto anzeigen | Windows, Linux | **ja** | C1, D1 |
| C3 | Modul Nextcloud (WebDAV, Anmeldung im Browser) | Rust-Kern | nein | C1 |
| C4 | Modul Google Drive (App-Ordner, OAuth) | Rust-Kern | nein | C1, A3 |
| C5 | Modul CloudKit Web Services | Rust-Kern | nein | C1, A2 |
| C6 | Einstellungen „Abgleich“ mit Wahl des Speicherorts und Anmeldung | Mac, Windows | **ja** | C3 bis C5, D2 |
| C7 | Einstellungsseite und „Abgleich“ | Linux (GTK, Plasma) | **ja** | C3 bis C5, D2, #29 |

C3, C4 und C5 sind voneinander unabhängig. C6 kann mit dem ersten fertigen Modul beginnen und die
übrigen Speicherorte nachziehen.

### 13.3 Danach

| Nr. | Issue | Plattform | Sichtbar | Braucht |
|---|---|---|---|---|
| E1 | Nextcloud und Google Drive, Module in Swift, eigene Anmeldung | iPhone | **ja** | C6, eigener Entwurf |
| E2 | Lokaler Sync-Ordner als weiterer Speicherort | Mac, Windows, Linux | **ja** | C6, kleiner Entwurf |
| E3 | Limits abgleichen | alle | **ja** | eigenes Konzept |
| E4 | Eigener Stichtag je Konto | alle | **ja** | eigener Entwurf |

SPEC, README und CLAUDE.md ändert jeweils das Issue mit, das die Sache umsetzt; ein eigenes
Doku-Issue braucht es nicht.

[ck]: https://developer.apple.com/library/archive/documentation/DataManagement/Conceptual/CloudKitWebServicesReference/SettingUpWebServices.html
[jst]: https://github.com/crmitchelmore/justspeaktoit/issues/1815
[gains]: https://gainsbook.app/notes/cloudkit-mcp
[login]: https://docs.nextcloud.com/server/latest/developer_manual/client_apis/LoginFlow/index.html
[versionen]: https://docs.nextcloud.com/server/latest/admin_manual/configuration_files/file_versioning.html
[bruteforce]: https://docs.nextcloud.com/server/latest/admin_manual/configuration_server/bruteforce_configuration.html
[appdata]: https://developers.google.com/workspace/drive/api/guides/appdata
[gnative]: https://developers.google.com/identity/protocols/oauth2/native-app
[gverify]: https://support.google.com/cloud/answer/13463073
