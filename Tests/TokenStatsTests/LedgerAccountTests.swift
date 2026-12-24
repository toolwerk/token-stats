import Foundation
import Testing
import TokenStatsCore
@testable import TokenStats

// Kontozuordnung im Verbrauchsaggregat (Konzept „Geräteabgleich“ §2.3, Issue B1): Konto aus dem
// Log, Subagent über die Elternsitzung, Ordner mit genau einem Konto, sonst „Nicht zugeordnet“.
// Dazu die Migration von Schema 2 ohne Verlust alter Tage.

@Suite struct LedgerAccountTests {
    private let accountA = UsageAccountKey.claude(accountUuid: "uuid-a", organizationUuid: "org-a")!
    private let accountB = UsageAccountKey.claude(accountUuid: "uuid-b", organizationUuid: "org-b")!
    private let codexAccount = UsageAccountKey.codex(accountID: "acct-1")!

    private func makeDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appending(path: "ledger-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ lines: [String], to url: URL, append: Bool = false) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let text = lines.map { $0 + "\n" }.joined()
        if append, let handle = try? FileHandle(forWritingTo: url) {
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(text.utf8))
            try handle.close()
        } else {
            try Data(text.utf8).write(to: url)
        }
    }

    private func owner(_ uuid: String, _ org: String) -> String {
        #"{"type":"session-owner","accountUuid":"\#(uuid)","organizationUuid":"\#(org)","via":"x","sessionId":"s"}"#
    }

    private func answer(_ id: String, day: String = "2026-12-17", input: Int = 10, output: Int = 5) -> String {
        #"{"type":"assistant","timestamp":"\#(day)T12:00:00.000Z","requestId":"r-\#(id)","message":{"id":"m-\#(id)","model":"claude-opus-5","usage":{"input_tokens":\#(input),"output_tokens":\#(output)}}}"#
    }

    private func roots(claude: [URL] = [], codex: [URL] = [], owners: [(URL, String?)] = []) -> UsageLedger.Roots {
        var roots = UsageLedger.Roots(claude: claude, codex: codex)
        for (folder, account) in owners { roots.addOwner(folder, account: account) }
        return roots
    }

    private func total(_ rows: [UsageLedger.AccountRow], _ account: String?) -> TokenCounts {
        rows.filter { $0.account == account }.reduce(TokenCounts()) { $0 + $1.counts }
    }

    // MARK: Regel 1: Konto im Log

    @Test func claudeUsesLastSessionOwnerBeforeEachAnswer() async throws {
        let dir = try makeDir()
        let projects = dir.appending(path: "projects")
        try write([
            answer("0"),                     // vor jeder session-owner-Zeile: nicht zugeordnet
            owner("uuid-a", "org-a"), answer("1"),
            owner("uuid-b", "org-b"), answer("2", input: 100),
        ], to: projects.appending(path: "p/s1.jsonl"))
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        await ledger.scan(roots(claude: [projects]))

        let rows = await ledger.accountRows(provider: "claude", from: "2026-12-01", through: "2026-12-31")
        #expect(total(rows, accountA) == TokenCounts(input: 10, output: 5))
        #expect(total(rows, accountB) == TokenCounts(input: 100, output: 5))
        #expect(total(rows, nil) == TokenCounts(input: 10, output: 5))
        // Die Seite „Verbrauch“ sieht weiter die Summe je Tag und Modell.
        let sums = await ledger.rows(provider: "claude", from: "2026-12-01", through: "2026-12-31")
        #expect(sums == [UsageRow(day: "2026-12-17", model: "claude-opus-5", counts: TokenCounts(input: 120, output: 15))])
    }

    @Test func accountSurvivesIncrementalScans() async throws {
        let dir = try makeDir()
        let projects = dir.appending(path: "projects")
        let file = projects.appending(path: "p/s1.jsonl")
        try write([owner("uuid-a", "org-a"), answer("1")], to: file)
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        await ledger.scan(roots(claude: [projects]))
        try write([answer("2")], to: file, append: true)
        await ledger.scan(roots(claude: [projects]))

        let rows = await ledger.accountRows(provider: "claude", from: "2026-12-17", through: "2026-12-17")
        #expect(rows == [UsageLedger.AccountRow(day: "2026-12-17", account: accountA, model: "claude-opus-5",
                                                counts: TokenCounts(input: 20, output: 10))])
    }

    @Test func halfWrittenLineWaitsForNextScan() async throws {
        let dir = try makeDir()
        let projects = dir.appending(path: "projects")
        let file = projects.appending(path: "p/s1.jsonl")
        let line = answer("1")
        let cut = line.index(line.startIndex, offsetBy: line.count / 2)
        try write([owner("uuid-a", "org-a")], to: file)
        try FileHandle(forWritingTo: file).writeEnd(String(line[..<cut]))
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        await ledger.scan(roots(claude: [projects]))
        #expect(await ledger.accountRows(provider: "claude", from: "2026-12-17", through: "2026-12-17").isEmpty)

        try FileHandle(forWritingTo: file).writeEnd(String(line[cut...]) + "\n")
        await ledger.scan(roots(claude: [projects]))
        let rows = await ledger.accountRows(provider: "claude", from: "2026-12-17", through: "2026-12-17")
        #expect(rows.map(\.account) == [accountA])
    }

    @Test func aggregateHoldsNoIdentifiersInPlainText() async throws {
        let dir = try makeDir()
        let projects = dir.appending(path: "projects")
        let home = dir.appending(path: ".codex")
        try write([owner("uuid-a", "org-a"), answer("1")], to: projects.appending(path: "p/s1.jsonl"))
        try write([
            #"{"type":"session_meta","timestamp":"2026-12-17T12:00:00.000Z","payload":{"creator_account_id":"acct-1","creator_user_id":"user@example.com"}}"#,
            #"{"type":"event_msg","timestamp":"2026-12-17T12:00:01.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":5,"output_tokens":1}}}}"#,
        ], to: home.appending(path: "sessions/rollout-1.jsonl"))
        let url = dir.appending(path: "usage.sqlite")
        let ledger = try UsageLedger(url: url)
        await ledger.scan(roots(claude: [projects], codex: [home]))

        let db = try SQLiteDB(path: url.path)
        var text = ""
        for table in ["files", "seen", "daily", "legacy_daily"] {
            for row in try db.run("SELECT * FROM \(table)") {
                text += row.compactMap(\.text).joined(separator: "|") + "\n"
            }
        }
        #expect(text.contains(accountA) && text.contains(codexAccount), "Kontoschlüssel stehen drin")
        for secret in ["uuid-a", "org-a", "acct-1", "user@example.com", "@"] {
            #expect(!text.contains(secret), "\(secret) im Klartext")
        }
    }

    @Test func codexUsesSessionMeta() async throws {
        let dir = try makeDir()
        let home = dir.appending(path: ".codex")
        try write([
            #"{"type":"session_meta","timestamp":"2026-12-17T12:00:00.000Z","payload":{"id":"x","creator_account_id":"acct-1"}}"#,
            #"{"type":"turn_context","payload":{"model":"gpt-5.5"}}"#,
            #"{"type":"event_msg","timestamp":"2026-12-17T12:00:01.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":100,"cached_input_tokens":40,"output_tokens":7}}}}"#,
        ], to: home.appending(path: "sessions/2026/12/17/rollout-1.jsonl"))
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        await ledger.scan(roots(codex: [home]))

        let rows = await ledger.accountRows(provider: "codex", from: "2026-12-17", through: "2026-12-17")
        #expect(rows == [UsageLedger.AccountRow(day: "2026-12-17", account: codexAccount, model: "gpt-5.5",
                                                counts: TokenCounts(input: 60, output: 7, cacheRead: 40))])
    }

    @Test func codexWithoutCreatorAccountUsesFolder() async throws {
        let dir = try makeDir()
        let home = dir.appending(path: ".codex")
        try write([
            #"{"type":"session_meta","timestamp":"2026-12-17T12:00:00.000Z","payload":{"id":"x"}}"#,
            #"{"type":"turn_context","payload":{"model":"gpt-5.5"}}"#,
            #"{"type":"event_msg","timestamp":"2026-12-17T12:00:01.000Z","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":30,"output_tokens":3}}}}"#,
        ], to: home.appending(path: "sessions/2026/12/17/rollout-old.jsonl"))
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        await ledger.scan(roots(codex: [home], owners: [(home, codexAccount)]))

        let rows = await ledger.accountRows(provider: "codex", from: "2026-12-17", through: "2026-12-17")
        #expect(rows == [UsageLedger.AccountRow(day: "2026-12-17", account: codexAccount, model: "gpt-5.5",
                                                counts: TokenCounts(input: 30, output: 3))])
    }

    // MARK: Regel 2: Subagent

    @Test func subagentInheritsParentSession() async throws {
        let dir = try makeDir()
        let projects = dir.appending(path: "projects")
        try write([owner("uuid-a", "org-a"), answer("1")], to: projects.appending(path: "p/s1.jsonl"))
        try write([answer("2", input: 7)], to: projects.appending(path: "p/s1/subagents/agent-1.jsonl"))
        try write([answer("3", input: 9)], to: projects.appending(path: "p/s2/subagents/agent-1.jsonl"))
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        await ledger.scan(roots(claude: [projects]))

        let rows = await ledger.accountRows(provider: "claude", from: "2026-12-17", through: "2026-12-17")
        #expect(total(rows, accountA) == TokenCounts(input: 17, output: 10))
        #expect(total(rows, nil) == TokenCounts(input: 9, output: 5), "Elternsitzung ohne Konto: nicht zugeordnet")
    }

    @Test func parentKeyOfSubagent() {
        let root = URL(filePath: "/x/projects")
        #expect(UsageLedger.parentKey(URL(filePath: "/x/projects/p/s1/subagents/a.jsonl"), root: root) == "claude:/p/s1.jsonl")
        #expect(UsageLedger.parentKey(URL(filePath: "/x/projects/p/s1.jsonl"), root: root) == nil)
    }

    // MARK: Regel 3 und 4: Ordner, sonst nicht zugeordnet

    @Test func folderWithExactlyOneAccountAssigns() async throws {
        let dir = try makeDir()
        let own = dir.appending(path: "own/projects")
        let shared = dir.appending(path: "shared/projects")
        let unknown = dir.appending(path: "unknown/projects")
        try write([answer("1")], to: own.appending(path: "p/s.jsonl"))
        try write([answer("2", input: 20)], to: shared.appending(path: "p/shared.jsonl"))
        try write([answer("3", input: 30)], to: unknown.appending(path: "p/unknown.jsonl"))
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        await ledger.scan(roots(claude: [own, shared, unknown], owners: [
            (own, accountA),
            (shared, accountA), (shared, accountB),   // geteilt: geraten wird nicht
            (unknown, nil),                           // Konto ohne bekannten Schlüssel
        ]))

        let rows = await ledger.accountRows(provider: "claude", from: "2026-12-17", through: "2026-12-17")
        #expect(total(rows, accountA) == TokenCounts(input: 10, output: 5))
        #expect(total(rows, nil) == TokenCounts(input: 50, output: 10))
        #expect(!rows.contains { $0.account == accountB })
    }

    @Test func ownersFollowSymlinks() throws {
        let dir = try makeDir()
        let real = dir.appending(path: ".claude/projects")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dir.appending(path: ".claude-2"), withIntermediateDirectories: true)
        let link = dir.appending(path: ".claude-2/projects")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        var roots = UsageLedger.Roots(claude: [real, link], codex: [])
        roots.addOwner(real, account: accountA)
        #expect(roots.owner(of: link) == accountA)
        roots.addOwner(link, account: accountB)
        #expect(roots.owner(of: real) == nil)
    }

    // MARK: Migration von Schema 2

    /// Aggregat wie bis Schema 2: Tag und Modell, ohne Konto.
    private func makeSchema2(_ url: URL, rows: [(provider: String, day: String, model: String, input: Int, output: Int)]) throws {
        let db = try SQLiteDB(path: url.path)
        try db.exec("""
            CREATE TABLE files (key TEXT PRIMARY KEY, offset INTEGER NOT NULL, state TEXT);
            CREATE TABLE seen (id TEXT PRIMARY KEY, output INTEGER NOT NULL) WITHOUT ROWID;
            CREATE TABLE daily (
                provider TEXT NOT NULL, day TEXT NOT NULL, model TEXT NOT NULL,
                input INTEGER NOT NULL, output INTEGER NOT NULL,
                cache_write_5m INTEGER NOT NULL, cache_write_1h INTEGER NOT NULL, cache_read INTEGER NOT NULL,
                PRIMARY KEY (provider, day, model)
            );
            PRAGMA user_version = 2;
            """)
        for row in rows {
            try db.run("INSERT INTO daily VALUES (?, ?, ?, ?, ?, 0, 0, ?)",
                       [.text(row.provider), .text(row.day), .text(row.model), .int(row.input), .int(row.output), .int(1)])
        }
        try db.run("INSERT INTO files VALUES ('claude:/p/s1.jsonl', 999999, NULL)")
    }

    @Test func migrationKeepsDaysWithoutLogsAndNeverCountsTwice() async throws {
        let dir = try makeDir()
        let url = dir.appending(path: "usage.sqlite")
        try makeSchema2(url, rows: [
            ("claude", "2026-08-01", "claude-opus-5", 500, 50),   // Logs längst gelöscht
            ("claude", "2026-12-17", "claude-opus-5", 25, 12),    // Logs teils noch da
            ("codex", "2026-08-01", "gpt-5.5", 70, 7),
        ])
        let projects = dir.appending(path: "projects")
        try write([owner("uuid-a", "org-a"), answer("1"), answer("2")], to: projects.appending(path: "p/s1.jsonl"))

        let ledger = try UsageLedger(url: url)
        await ledger.scan(roots(claude: [projects]))

        let rows = await ledger.accountRows(provider: "claude", from: "2026-01-01", through: "2026-12-31")
        #expect(rows == [
            UsageLedger.AccountRow(day: "2026-08-01", account: nil, model: "claude-opus-5",
                                   counts: TokenCounts(input: 500, output: 50, cacheRead: 1)),
            UsageLedger.AccountRow(day: "2026-12-17", account: nil, model: "claude-opus-5",
                                   counts: TokenCounts(input: 5, output: 2, cacheRead: 1)),
            UsageLedger.AccountRow(day: "2026-12-17", account: accountA, model: "claude-opus-5",
                                   counts: TokenCounts(input: 20, output: 10)),
        ].sorted { ($0.day, $0.account ?? "") < ($1.day, $1.account ?? "") })
        // Summen wie vor der Migration.
        let sums = await ledger.rows(provider: "claude", from: "2026-01-01", through: "2026-12-31")
        #expect(sums.first { $0.day == "2026-12-17" }?.counts == TokenCounts(input: 25, output: 12, cacheRead: 1))
        #expect(await ledger.rows(provider: "codex", from: "2026-08-01", through: "2026-08-01")
            == [UsageRow(day: "2026-08-01", model: "gpt-5.5", counts: TokenCounts(input: 70, output: 7, cacheRead: 1))])

        // Kommen später mehr Logs dazu, als das alte Aggregat kannte, zählt nichts doppelt.
        try write([answer("3", input: 40)], to: projects.appending(path: "p/s1.jsonl"), append: true)
        await ledger.scan(roots(claude: [projects]))
        let later = await ledger.accountRows(provider: "claude", from: "2026-12-17", through: "2026-12-17")
        #expect(total(later, accountA) == TokenCounts(input: 60, output: 15))
        #expect(total(later, nil) == TokenCounts(cacheRead: 1), "nur der Rest, den die Logs nicht belegen")
    }

    @Test func migrationRunsOnceAndReopenKeepsData() async throws {
        let dir = try makeDir()
        let url = dir.appending(path: "usage.sqlite")
        try makeSchema2(url, rows: [("claude", "2026-08-01", "claude-opus-5", 500, 50)])
        do {
            let ledger = try UsageLedger(url: url)
            await ledger.scan(roots())
        }
        let reopened = try UsageLedger(url: url)
        let rows = await reopened.rows(provider: "claude", from: "2026-08-01", through: "2026-08-01")
        #expect(rows.first?.counts == TokenCounts(input: 500, output: 50, cacheRead: 1))
        let version = try SQLiteDB(path: url.path).run("PRAGMA user_version").first?.first?.int
        #expect(version == UsageLedger.schemaVersion)
    }

    @Test func freshDatabaseStartsEmpty() async throws {
        let dir = try makeDir()
        let ledger = try UsageLedger(url: dir.appending(path: "usage.sqlite"))
        #expect(await ledger.accountRows(provider: "claude", from: "2026-01-01", through: "2026-12-31").isEmpty)
    }

    // MARK: Konten der Einstellungen

    @Test func providersCarryUsageKey() throws {
        let dir = try makeDir()
        let folder = dir.appending(path: ".claude-2")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let json = #"{"oauthAccount":{"accountUuid":"uuid-a","organizationUuid":"org-a","emailAddress":"a@example.com"}}"#
        try Data(json.utf8).write(to: folder.appending(path: ".claude.json"))
        #expect(ClaudeProvider(configDirectory: folder).source.usageKey == accountA)

        let codex = dir.appending(path: ".codex-2")
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        try Data(#"{"tokens":{"account_id":"acct-1"}}"#.utf8).write(to: codex.appending(path: "auth.json"))
        #expect(CodexProvider(home: codex).source.usageKey == codexAccount)
    }
}

private extension FileHandle {
    /// Hängt Text ohne Zeilenende an, wie ein Log, das gerade geschrieben wird.
    func writeEnd(_ text: String) throws {
        try seekToEnd()
        try write(contentsOf: Data(text.utf8))
        try close()
    }
}
