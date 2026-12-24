# Änderungen

Jede Version hat einen Abschnitt `## X.Y.Z`. `make publish` übernimmt ihn als Text für
das GitHub-Release und für den Update-Dialog in der App.

## Unveröffentlicht

- **iCloud fürs iPhone eingeschaltet:** Release-Builds tragen jetzt die iCloud-Berechtigung,
  der Schalter „Stand nach iCloud übertragen“ (Einstellungen → iPhone) ist nicht mehr
  ausgegraut. Standard bleibt aus.

## 0.5.0

- **Mehrere Konten je Anbieter:** Wer zwei Claude- oder Codex-Abos hat (etwa privat und
  Firma), sieht jetzt beide. Token Stats findet Ordner wie `~/.claude-2` selbst, weitere fügst
  du in den Einstellungen unter „Konten“ hinzu. Limits gelten je Konto, der Verbrauch wird je
  Anbieter zusammengerechnet.
- **Popover:** Die Anbieter-Tabs bleiben, wie sie waren. Hat ein Anbieter mehrere Konten,
  wählst du das Konto auf „Limits“ in einer Leiste darunter. Sie bricht bei vielen Konten um
  und kürzt keine Namen. Ein Konto, dessen Ordner fehlt oder das nicht angemeldet ist, bleibt
  grau mit „!“ sichtbar und sagt, was zu tun ist. Befehle in Hinweisen stehen in einer
  eigenen Zeile und lassen sich per Rechtsklick kopieren.
- **Einstellungen „Konten“:** Konten stehen in Gruppen je Anbieter, mit Herkunft, E-Mail und
  Ordner. Die Bezeichnung änderst du über den Stift, höchstens 24 Zeichen. Fehlt ein von Hand
  hinzugefügter Ordner oder gehört er zum selben Konto wie ein anderer, sagt die Zeile das,
  und du kannst ihn entfernen.
- **Widget „Limits“ mit Kontoauswahl:** Die Auswahl nennt jedes Konto beim Namen, dazu
  „Claude – knappstes Konto“. Ein bestehendes Widget auf „Claude“ zeigt weiter das
  Standardkonto. Große Widgets zeigen bei vielen Konten eine Zeile je Konto mit dem
  knappsten Limit; was nicht mehr passt, fasst eine Zeile zusammen („+7 weitere Konten ·
  höchstens 26 %“).
- **Widgets repariert:** Pace-Marke und „Reset in …“ rücken alle 15 Minuten weiter, ein
  abgelaufenes Limit steht zur Reset-Zeit auf 0 %, und „Heute“ springt um Mitternacht auf den
  neuen Tag, auch wenn die App gerade nichts Neues meldet. Die App lädt die Widgets nur noch
  neu, wenn sich wirklich etwas geändert hat. Das schont das Kontingent, das macOS fürs
  Neuladen von Widgets vergibt; ist es aufgebraucht, bleiben Widgets stehen.
- **Widgets einheitlich gestaltet:** Alle Widgets nutzen dieselben Schriftgrößen und festen
  Abstände; Text wird nicht mehr verkleinert und nie mit „…“ abgeschnitten. Passt nicht
  alles, wählt das Widget eine knappere Darstellung. Das große Limits-Widget läuft nicht mehr
  über und zeigt auch Konten mit Fehler. Das kleine Limits-Widget zeigt die zwei knappsten
  Limits. Balken sind wieder 6 pt hoch, Kurzbalken 4 pt.
- **Neu: extragroße Widgets auf dem Mac** (nur Schreibtisch): Limits aller Konten in zwei
  Spalten, Verbrauch mit breitem Tagesdiagramm und Modellen in zwei Spalten.
- **Windows:** Mehrere Konten wie auf dem Mac (`%USERPROFILE%\.claude-*`, Abschnitt „Konten“,
  Kontoleiste im Popup), Befehle in Hinweisen als eigene Zeile, bessere Kontraste.
- **Linux:** Die Tray- und Plasma-Widgets zeigen ein Konto je Tab (`~/.claude-*`,
  `CLAUDE_CONFIG_DIR`, `TOKENSTATS_CLAUDE_DIRS`) und Fehler als ganzen Satz, mit Zahlen und
  Wochentagen auf Deutsch.
- **Linux: Codex und Antigravity:** Neben Claude zeigen die Widgets jetzt auch Codex (mehrere
  Konten: `~/.codex-*`, `CODEX_HOME`, `TOKENSTATS_CODEX_DIRS`) und die Antigravity-CLI `agy`
  mit Gemini-Limits für 5 Stunden und die Woche. Welche Limits in der Taskleiste stehen,
  stellst du je Limit ein.
- **Neues Zuhause:** Token Stats liegt jetzt unter `github.com/toolwerk/token-stats`;
  Downloads und Update-Feed kommen von dort. Wer 0.4.0 oder älter hat, installiert 0.5.0
  einmal von Hand, danach aktualisiert sich die App wieder selbst.
- **Für Entwickler:** Debug-Builds haben eine eigene Bundle-ID (`de.mahype.TokenStats.debug`)
  und App Group, damit sie die installierte App und ihre Widgets nicht verdrängen.
  `make core-test` testet den gemeinsamen Kern ohne Xcode.

## 0.4.0

- **Widgets für den Mac:** Zwei neue Widgets für Schreibtisch und Mitteilungszentrale zeigen
  Verbrauch (Heute, 7 Tage, 30 Tage, Abrechnungsmonat; je Anbieter wählbar) und Limits mit
  Reset-Zeit und Pace-Marke, ohne dass du das Popover öffnen musst. Ein Klick springt auf die
  passende Seite. Die Widgets lesen nur den Stand, den die App schreibt, und fragen selbst
  nichts ab; das Abfrageintervall bleibt bei mindestens 300 s.
- **Linux:** Tray- und Plasma-Widgets für Claude-Limits und Verbrauch (`linux/`). Sie fragen
  höchstens alle 300 s ab, beachten Retry-After und zeigen bei Fehlern den letzten Stand.

## 0.3.3

- **Claude wieder abrufbar:** Anthropic liefert das Fünf-Stunden-Fenster nicht mehr mit,
  die App meldete deshalb „Unerwartete Antwort vom Server“. Jetzt erscheinen Woche und
  Modell-Limits auch ohne Session-Zeile. Das Extra-Guthaben steht in der Währung des
  Kontos (etwa Euro) statt fest in Dollar. Die Korrektur gilt für macOS und Windows.
- **Ollama wieder abrufbar:** Limits und Guthaben kommen jetzt aus `/api/balance`,
  nachdem Ollama `/api/usage` auf Nutzungsstatistiken umgestellt hat. Session- und
  Wochenlimits zeigen auch Reset-Zeiten; Guthabenpläne zeigen Monats- und Zusatzguthaben.
  Fehler beim ergänzenden Abruf von Statistik oder Plan lassen die Limits sichtbar.
  Die Korrektur gilt für macOS und Windows.

## 0.3.2

- **Preistabelle:** Claude Haiku 5.5 ist neu. Bei Claude Sonnet 5.5 kosten Cache-Treffer
  jetzt 0,10 $ statt 0,20 $ pro Million Tokens. Alle übrigen Preise sind mit den
  offiziellen Preisseiten abgeglichen, Stand 09.10.2026. Haiku 5.5 wird bei Anfragen
  über 100.000 Tokens teurer; der API-Vergleichswert rechnet mit dem Preis darunter.

## 0.3.1

- **Claude abgemeldet statt „abgelaufen“:** Hat sich die Claude-Code-CLI abgemeldet –
  etwa nach `/logout` oder einer gescheiterten Token-Erneuerung –, sagt Token Stats das
  jetzt so und nennt `claude auth login`. Bisher fiel die App auf eine veraltete
  Zugangsdatei zurück und meldete nur „Anmeldung abgelaufen“. Die Claude-Desktop-App
  hat eine eigene Anmeldung und bleibt davon unberührt.

## 0.3.0

- **Antigravity (Google):** Neuer Anbieter mit den Wochenlimits für Gemini und für
  Claude & GPT sowie dem Plan (z. B. „Google AI Plus“). Voraussetzung ist die
  Antigravity-CLI `agy`, einmal angemeldet. Weil Google-Tokens nur eine Stunde leben
  und nur `agy` sie erneuert, zeigt Token Stats danach den letzten Stand mit Hinweis.
- **Ollama Cloud:** Neuer Anbieter mit Session-, Wochen- und (je nach Plan)
  Monatslimit, den Anfragen je Modell und abgerechneten Kosten über den Plan.
  Voraussetzung ist `ollama signin`. Lokale Modelle haben kein Kontingent und tauchen
  nicht auf.
- **Wie aktuell sind die Zahlen?** Neuer README-Abschnitt: Was jeder Anbieter braucht,
  damit die Limits aktuell bleiben. Die Verbrauchsseite sagt jetzt ausdrücklich, dass
  sie nur Nutzung auf diesem Mac enthält.
- **Zusatzwerte umbrechen:** Passen die Chips unter den Balken nicht in eine Zeile,
  fließen sie in die nächste.
- **Tabs alphabetisch:** Die Anbieter stehen in fester Reihenfolge nach Namen statt
  nach Dringlichkeit. Beim Öffnen ist weiterhin der knappste Anbieter ausgewählt.
- **Reset ohne Abfrage:** Ist der Reset-Zeitpunkt eines Limits erreicht, steht es sofort
  auf 0 %, auch wenn gerade keine Abfrage möglich ist.
- **Claude-Anmeldung:** Nach „Anmeldung abgelaufen“ erkennt Token Stats ein erneuertes
  Token jetzt innerhalb von 30 s statt erst nach dem nächsten Abfrageintervall. Der
  Hinweis sagt genauer, was zu tun ist: Die Claude-Desktop-App erneuert das Token der
  CLI nicht, dafür muss `claude` einmal im Terminal laufen.
- **Preistabelle:** API-Vergleichswerte jetzt auch für GPT-6 (Sol, 6.1 Sol, Luna, Astra)
  und Claude Sonnet 5.5. Stand 05.10.2026.

## 0.2.0

- **Automatische Updates:** Token Stats sucht einmal täglich nach einer neuen Version und
  installiert sie beim Beenden. Abschaltbar unter Einstellungen → Updates, dort auch
  „Jetzt suchen“. Ab dieser Version ist kein manueller Download mehr nötig.
- **Pace als Fläche:** Der Abstand zwischen Verbrauch und Zeitmarke ist im Balken
  schraffiert und darunter in Zeit umgerechnet – „1 Tag vorgegriffen“, „4 Tage
  ungenutzt“ oder „im Takt“ statt „18 Pkt. über Plan“.

## 0.1.1

- Signiert und von Apple notarisiert – die App startet ohne Gatekeeper-Warnung.
  Funktional identisch mit 0.1.0.

## 0.1.0

- Erste Version: Limits für Claude Code und Codex in der Menüleiste, Verbrauchsseite mit
  Tokens und API-Vergleichswert.
