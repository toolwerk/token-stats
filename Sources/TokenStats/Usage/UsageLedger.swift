import Foundation
import TokenStatsCore

/// Liest die Session-Logs inkrementell ein und hält Tokens pro Tag und Modell
/// in einer kleinen SQLite-Datei (SPEC §7). Beim Öffnen wird nichts neu geparst.
actor UsageLedger {
    typealias Row = UsageRow

    private let db: SQLiteDB
    private let calendar = Calendar.current

    /// Schemaversion. 3 = Konto im Schlüssel (Konzept „Geräteabgleich“ §2.3). Von 2 wird ohne
    /// Verlust migriert, jede andere Abweichung verwirft das Aggregat und liest neu ein.
    static let schemaVersion = 3

    /// Tabellen von Schema 3. `account` ist der Kontoschlüssel (`UsageAccountKey`), leer =
    /// „Nicht zugeordnet“. `legacy_daily` hält das Aggregat aus Schema 2 (ohne Konto): Es kann
    /// Tage enthalten, deren Logs längst gelöscht sind. Was davon nach dem Neueinlesen fehlt,
    /// zählt bei der Abfrage als „Nicht zugeordnet“ (`accountRows`).
    private static let tables = """
        CREATE TABLE files (key TEXT PRIMARY KEY, offset INTEGER NOT NULL, state TEXT);
        CREATE TABLE seen (id TEXT PRIMARY KEY, output INTEGER NOT NULL) WITHOUT ROWID;
        CREATE TABLE daily (
            provider TEXT NOT NULL, day TEXT NOT NULL, account TEXT NOT NULL, model TEXT NOT NULL,
            input INTEGER NOT NULL, output INTEGER NOT NULL,
            cache_write_5m INTEGER NOT NULL, cache_write_1h INTEGER NOT NULL, cache_read INTEGER NOT NULL,
            PRIMARY KEY (provider, day, account, model)
        );
        CREATE TABLE IF NOT EXISTS legacy_daily (
            provider TEXT NOT NULL, day TEXT NOT NULL, model TEXT NOT NULL,
            input INTEGER NOT NULL, output INTEGER NOT NULL,
            cache_write_5m INTEGER NOT NULL, cache_write_1h INTEGER NOT NULL, cache_read INTEGER NOT NULL,
            PRIMARY KEY (provider, day, model)
        );
        """

    init(url: URL = UsageLedger.defaultURL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        db = try SQLiteDB(path: url.path)
        let version = try db.run("PRAGMA user_version").first?.first?.int ?? 0
        switch version {
        case Self.schemaVersion:
            break
        case 2:
            // Altes Aggregat behalten, Lesestände verwerfen: Alle Logs werden neu eingelesen,
            // diesmal mit Konto. Nichts geht verloren, nichts zählt doppelt (`accountRows`).
            try db.exec("""
                BEGIN;
                DROP TABLE IF EXISTS legacy_daily;
                ALTER TABLE daily RENAME TO legacy_daily;
                DROP TABLE IF EXISTS files; DROP TABLE IF EXISTS seen;
                \(Self.tables)
                PRAGMA user_version = \(Self.schemaVersion);
                COMMIT;
                """)
        default:
            try db.exec("""
                DROP TABLE IF EXISTS files; DROP TABLE IF EXISTS seen; DROP TABLE IF EXISTS daily;
                DROP TABLE IF EXISTS legacy_daily;
                \(Self.tables)
                PRAGMA user_version = \(Self.schemaVersion);
                """)
        }
    }

    static var defaultURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "TokenStats/usage.sqlite")
    }

    // MARK: Einlesen

    /// Ordner, deren Logs eingelesen werden – je Anbieter die Ordner aller Konten
    /// (SPEC §6 „Mehrere Konten“): Claude `<ordner>/projects`, Codex `<ordner>`.
    struct Roots: Equatable, Sendable {
        var claude: [URL]
        var codex: [URL]
        /// Kontoschlüssel je Log-Ordner (echter Pfad) aller bekannten Konten, auch ausgeblendeter.
        /// `""` steht für ein Konto ohne bekannten Schlüssel. Nur ein Ordner mit genau einem
        /// bekannten Konto ordnet Logs ohne Kontofeld zu (Konzept §2.3, Regel 3).
        var owners: [String: Set<String>] = [:]

        static var standard: Roots {
            let home = FileManager.default.homeDirectoryForCurrentUser
            return Roots(claude: [home.appending(path: ".claude/projects")], codex: [home.appending(path: ".codex")])
        }

        /// Trägt ein Konto als Besitzer seines Log-Ordners ein.
        mutating func addOwner(_ folder: URL, account: String?) {
            owners[UsageLedger.realPath(folder), default: []].insert(account ?? "")
        }

        /// Das eine Konto, dem dieser Ordner gehört; `nil` bei keinem, mehreren oder unbekanntem.
        func owner(of folder: URL) -> String? {
            guard let accounts = owners[UsageLedger.realPath(folder)], accounts.count == 1,
                  let account = accounts.first, !account.isEmpty
            else { return nil }
            return account
        }
    }

    static func realPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    /// Liest alle neuen Zeilen seit dem letzten Lauf. Liefert true, wenn sich etwas geändert hat.
    @discardableResult
    func scan(_ roots: Roots = .standard) -> Bool {
        var changed = false
        for file in claudeFiles(roots.claude) {
            let source = Source(provider: "claude", folderAccount: roots.owner(of: file.root), parentKey: file.parentKey)
            if ingest(key: file.key, url: file.url, source: source) { changed = true }
        }
        for file in codexFiles(roots.codex) {
            let source = Source(provider: "codex", folderAccount: roots.owner(of: file.root), parentKey: nil)
            if ingest(key: file.key, url: file.url, source: source) { changed = true }
        }
        return changed
    }

    /// Ordner mit demselben echten Pfad (Symlink zwischen zwei Konten) nur einmal.
    static func unique(_ roots: [URL]) -> [URL] {
        var seen: Set<String> = []
        return roots.map { $0.resolvingSymlinksInPath().standardizedFileURL }.filter { seen.insert($0.path).inserted }
    }

    private struct LogFile {
        var key: String
        var url: URL
        var root: URL
        /// Subagent: Schlüssel der Elternsitzung, deren Konto gilt (Konzept §2.3, Regel 2).
        var parentKey: String?
    }

    /// Woher eine Datei kommt und welches Konto ohne Kontofeld im Log gilt.
    private struct Source {
        var provider: String
        var folderAccount: String?
        var parentKey: String?
    }

    /// Schlüssel relativ zum Ordner: Dieselbe Datei unter zwei Konten zählt nur einmal,
    /// und der Lesestand des Standardkontos bleibt gültig. Subagenten
    /// (`<sitzung>/subagents/*.jsonl`) kommen nach allen Sitzungen, damit das Konto der
    /// Elternsitzung schon feststeht.
    private func claudeFiles(_ roots: [URL]) -> [LogFile] {
        let files = Self.unique(roots).flatMap { root in
            jsonlFiles(under: root).map { url in
                LogFile(key: Self.claudeKey(url, root: root), url: url, root: root, parentKey: Self.parentKey(url, root: root))
            }
        }
        return files.filter { $0.parentKey == nil } + files.filter { $0.parentKey != nil }
    }

    private static func claudeKey(_ url: URL, root: URL) -> String {
        "claude:" + url.path.dropFirst(root.path.count)
    }

    /// `<projekt>/<sitzung>/subagents/agent-….jsonl` → Schlüssel von `<projekt>/<sitzung>.jsonl`.
    static func parentKey(_ url: URL, root: URL) -> String? {
        let folder = url.deletingLastPathComponent()
        guard folder.lastPathComponent == "subagents" else { return nil }
        let session = folder.deletingLastPathComponent()
        guard session.path.count > root.path.count else { return nil }
        return claudeKey(session.deletingLastPathComponent().appending(path: session.lastPathComponent + ".jsonl"), root: root)
    }

    /// Schlüssel ist der Dateiname: Codex verschiebt fertige Sessions nach
    /// `archived_sessions`, der Lesestand soll mitwandern.
    private func codexFiles(_ roots: [URL]) -> [LogFile] {
        Self.unique(roots).flatMap { root in
            ["sessions", "archived_sessions"].flatMap { folder in
                jsonlFiles(under: root.appending(path: folder)).map {
                    LogFile(key: "codex:" + $0.lastPathComponent, url: $0, root: root, parentKey: nil)
                }
            }
        }
    }

    private func jsonlFiles(under root: URL) -> [URL] {
        guard let enumerator = FileManager.default.enumerator(
            at: root, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "jsonl" }
    }

    private func ingest(key: String, url: URL, source: Source) -> Bool {
        let provider = source.provider
        guard let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int else { return false }
        let row = try? db.run("SELECT offset, state FROM files WHERE key = ?", [.text(key)]).first
        var offset = row?[0].int ?? 0
        let stored = row?[1].text.map { Data($0.utf8) }
        var codexState = stored.flatMap { try? JSONDecoder().decode(CodexLogParser.FileState.self, from: $0) }
            ?? CodexLogParser.FileState()
        var claudeState = stored.flatMap { try? JSONDecoder().decode(ClaudeLogParser.FileState.self, from: $0) }
            ?? ClaudeLogParser.FileState()
        if size < offset {
            // Datei neu geschrieben: von vorn. Claude ist über `seen` abgesichert.
            offset = 0
            codexState = CodexLogParser.FileState()
            claudeState = ClaudeLogParser.FileState()
        }
        guard size > offset, let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }

        // Konto ohne Kontofeld im Log: erst die Elternsitzung, dann der Ordner (Konzept §2.3).
        let parentAccount = source.parentKey.flatMap(storedClaudeAccount)
        let fallback = parentAccount ?? source.folderAccount

        var buckets: [String: TokenCounts] = [:]   // "day\taccount\tmodel"
        var claudeKeys: [String: UsageEvent] = [:]
        var claudeOrder: [String] = []
        do {
            try handle.seek(toOffset: UInt64(offset))
            var pending = Data()
            while let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty {
                pending.append(chunk)
                var lineStart = pending.startIndex
                while let newline = pending[lineStart...].firstIndex(of: 0x0A) {
                    let line = pending[lineStart..<newline]
                    lineStart = pending.index(after: newline)
                    offset += line.count + 1
                    if provider == "claude" {
                        if let owner = ClaudeLogParser.owner(line) {
                            claudeState.account = owner
                            continue
                        }
                        guard var event = ClaudeLogParser.parse(line) else { continue }
                        event.account = claudeState.account ?? fallback
                        if let dedup = event.dedupKey {
                            // Innerhalb der Datei die letzte Zeile je Antwort behalten.
                            if claudeKeys.updateValue(event, forKey: dedup) == nil { claudeOrder.append(dedup) }
                        } else {
                            add(event, to: &buckets)
                        }
                    } else if var event = CodexLogParser.parse(line, state: &codexState) {
                        event.account = codexState.account ?? fallback
                        add(event, to: &buckets)
                    }
                }
                pending = Data(pending[lineStart...])
            }
            // Eine unvollständige letzte Zeile bleibt für den nächsten Lauf liegen.

            try db.transaction {
                // Die Output-Zahl einer Antwort wächst über ihre Log-Zeilen. Stand sie beim
                // letzten Lauf erst teilweise im Log, wird jetzt nur der Zuwachs nachgetragen.
                for dedup in claudeOrder {
                    guard var event = claudeKeys[dedup] else { continue }
                    let known = try db.run("SELECT output FROM seen WHERE id = ?", [.text(dedup)]).first?.first?.int
                    if let known {
                        guard event.counts.output > known else { continue }
                        try db.run("UPDATE seen SET output = ? WHERE id = ?", [.int(event.counts.output), .text(dedup)])
                        event.counts = TokenCounts(output: event.counts.output - known)
                    } else {
                        try db.run("INSERT INTO seen (id, output) VALUES (?, ?)", [.text(dedup), .int(event.counts.output)])
                    }
                    add(event, to: &buckets)
                }
                for (bucket, counts) in buckets {
                    let parts = bucket.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
                    try db.run("""
                        INSERT INTO daily (provider, day, account, model, input, output, cache_write_5m, cache_write_1h, cache_read)
                        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                        ON CONFLICT (provider, day, account, model) DO UPDATE SET
                            input = input + excluded.input, output = output + excluded.output,
                            cache_write_5m = cache_write_5m + excluded.cache_write_5m,
                            cache_write_1h = cache_write_1h + excluded.cache_write_1h,
                            cache_read = cache_read + excluded.cache_read
                        """, [.text(provider), .text(parts[0]), .text(parts[1]), .text(parts[2]),
                              .int(counts.input), .int(counts.output),
                              .int(counts.cacheWrite5m), .int(counts.cacheWrite1h), .int(counts.cacheRead)])
                }
                let state: Data? = provider == "codex" ? try? JSONEncoder().encode(codexState) : try? JSONEncoder().encode(claudeState)
                try db.run("INSERT OR REPLACE INTO files (key, offset, state) VALUES (?, ?, ?)",
                           [.text(key), .int(offset), state.map { .text(String(decoding: $0, as: UTF8.self)) } ?? .null])
            }
        } catch {
            NSLog("Token Stats: \(url.lastPathComponent) nicht lesbar: \(error)")
            return false
        }
        return !buckets.isEmpty
    }

    /// Konto, das die Elternsitzung zuletzt im Log nannte.
    private func storedClaudeAccount(_ key: String) -> String? {
        guard let text = (try? db.run("SELECT state FROM files WHERE key = ?", [.text(key)]))?.first?.first?.text
        else { return nil }
        return (try? JSONDecoder().decode(ClaudeLogParser.FileState.self, from: Data(text.utf8)))?.account
    }

    private func add(_ event: UsageEvent, to buckets: inout [String: TokenCounts]) {
        let key = "\(dayKey(event.timestamp))\t\(event.account ?? "")\t\(event.model)"
        buckets[key] = buckets[key, default: TokenCounts()] + event.counts
    }

    private func dayKey(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    // MARK: Abfrage

    /// Eine Zeile je Tag, Konto und Modell. `account == nil` = „Nicht zugeordnet“.
    struct AccountRow: Equatable, Sendable {
        var day: String
        var account: String?
        var model: String
        var counts: TokenCounts
    }

    /// Summen je Tag und Modell über alle Konten – für die Seite „Verbrauch“ wie bisher.
    func rows(provider: String, from: String, through: String) -> [Row] {
        var sums: [String: Row] = [:]
        var order: [String] = []
        for row in accountRows(provider: provider, from: from, through: through) {
            let key = "\(row.day)\t\(row.model)"
            if sums[key] == nil { order.append(key) }
            let sum = sums[key]?.counts ?? TokenCounts()
            sums[key] = Row(day: row.day, model: row.model, counts: sum + row.counts)
        }
        return order.compactMap { sums[$0] }
    }

    /// Tokens je Tag, Konto und Modell (Konzept „Geräteabgleich“ §2.3). Aus Schema 2
    /// übernommene Tage zählen, soweit die Logs sie nicht mehr belegen, als „Nicht
    /// zugeordnet“: je Tag, Modell und Tokenart der Rest `alt − neu eingelesen`, nie negativ.
    /// Kommen später Logs dazu, schrumpft der Rest von selbst – nichts zählt doppelt.
    func accountRows(provider: String, from: String, through: String) -> [AccountRow] {
        let result = (try? db.run("""
            SELECT day, account, model, input, output, cache_write_5m, cache_write_1h, cache_read
            FROM daily WHERE provider = ?1 AND day >= ?2 AND day <= ?3
            UNION ALL
            SELECT l.day, '', l.model,
                MAX(l.input - COALESCE(n.input, 0), 0), MAX(l.output - COALESCE(n.output, 0), 0),
                MAX(l.cache_write_5m - COALESCE(n.cache_write_5m, 0), 0),
                MAX(l.cache_write_1h - COALESCE(n.cache_write_1h, 0), 0),
                MAX(l.cache_read - COALESCE(n.cache_read, 0), 0)
            FROM legacy_daily l LEFT JOIN (
                SELECT day, model, SUM(input) AS input, SUM(output) AS output,
                    SUM(cache_write_5m) AS cache_write_5m, SUM(cache_write_1h) AS cache_write_1h,
                    SUM(cache_read) AS cache_read
                FROM daily WHERE provider = ?1 AND day >= ?2 AND day <= ?3 GROUP BY day, model
            ) n ON n.day = l.day AND n.model = l.model
            WHERE l.provider = ?1 AND l.day >= ?2 AND l.day <= ?3
            ORDER BY 1, 2, 3
            """, [.text(provider), .text(from), .text(through)])) ?? []
        var merged: [AccountRow] = []
        for row in result {
            let counts = TokenCounts(
                input: row[3].int, output: row[4].int,
                cacheWrite5m: row[5].int, cacheWrite1h: row[6].int, cacheRead: row[7].int
            )
            guard !counts.isZero else { continue }
            let account = row[1].text.flatMap { $0.isEmpty ? nil : $0 }
            let entry = AccountRow(day: row[0].text ?? "", account: account, model: row[2].text ?? "", counts: counts)
            // Neu eingelesenes und übernommenes „Nicht zugeordnet“ sind eine Zeile.
            if let last = merged.last, last.day == entry.day, last.account == entry.account, last.model == entry.model {
                merged[merged.count - 1].counts = last.counts + counts
            } else {
                merged.append(entry)
            }
        }
        return merged
    }
}
