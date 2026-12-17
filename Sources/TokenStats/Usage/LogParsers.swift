import Foundation
import TokenStatsCore

/// Ein Verbrauchsereignis aus einem Session-Log.
struct UsageEvent: Equatable, Sendable {
    var timestamp: Date
    var model: String
    var counts: TokenCounts
    /// Schlüssel für die globale Deduplizierung, `nil` = nicht deduplizieren.
    var dedupKey: String?
    /// Kontoschlüssel (`UsageAccountKey`); setzt der Ledger, `nil` = nicht zugeordnet.
    var account: String? = nil
}

/// Claude Code: `~/.claude/projects/**/*.jsonl`, eine Zeile je Inhaltsblock.
/// Dieselbe Antwort steht mehrfach im Log (und in fortgesetzten Sessions erneut),
/// daher Deduplizierung über `message.id` + `requestId` wie bei ccusage.
enum ClaudeLogParser {
    /// Schneller Vorfilter, bevor eine Zeile dekodiert wird.
    static let markers = [Data(#""type":"assistant""#.utf8), Data(#""usage""#.utf8)]

    private struct Line: Decodable {
        struct Message: Decodable {
            struct Usage: Decodable {
                struct CacheCreation: Decodable {
                    var ephemeral_5m_input_tokens: Int?
                    var ephemeral_1h_input_tokens: Int?
                }
                var input_tokens: Int?
                var output_tokens: Int?
                var cache_creation_input_tokens: Int?
                var cache_read_input_tokens: Int?
                var cache_creation: CacheCreation?
            }
            var id: String?
            var model: String?
            var usage: Usage?
        }
        var type: String?
        var timestamp: String?
        var requestId: String?
        var message: Message?
    }

    /// Lesestand je Datei: das Konto der letzten `session-owner`-Zeile (Konzept
    /// „Geräteabgleich“ §2.3). Gespeichert wird nur der Hash, nie die Kennung.
    struct FileState: Codable, Equatable {
        var account: String?
    }

    static let ownerMarker = Data(#""session-owner""#.utf8)
    static let maxOwnerLine = 4096

    private struct OwnerLine: Decodable {
        var type: String?
        var accountUuid: String?
        var organizationUuid: String?
    }

    /// Seit Claude Code 2.1.319 (November 2026) steht in jeder Sitzungsdatei, für welches
    /// Konto sie läuft: `{"type":"session-owner","accountUuid":…,"organizationUuid":…}`.
    /// Undokumentiert – fehlt die Zeile, greift die Zuordnung über Elternsitzung oder Ordner.
    static func owner(_ line: Data) -> String? {
        // Die Zeile ist kurz; lange Zeilen (Antworten, Tool-Ausgaben) nicht erst durchsuchen.
        guard line.count <= maxOwnerLine, line.range(of: ownerMarker) != nil,
              let decoded = try? JSONDecoder().decode(OwnerLine.self, from: line),
              decoded.type == "session-owner", let account = decoded.accountUuid
        else { return nil }
        return UsageAccountKey.claude(accountUuid: account, organizationUuid: decoded.organizationUuid)
    }

    static func parse(_ line: Data) -> UsageEvent? {
        guard markers.allSatisfy({ line.range(of: $0) != nil }),
              let decoded = try? JSONDecoder().decode(Line.self, from: line),
              decoded.type == "assistant",
              let message = decoded.message, let usage = message.usage,
              let model = message.model, model != "<synthetic>",
              let timestamp = decoded.timestamp.flatMap(Timestamp.parse)
        else { return nil }

        // Cache-Write nach Lebensdauer getrennt, weil 1 h teurer ist als 5 min.
        let write = usage.cache_creation_input_tokens ?? 0
        let write1h = usage.cache_creation?.ephemeral_1h_input_tokens ?? 0
        let write5m = usage.cache_creation?.ephemeral_5m_input_tokens ?? max(write - write1h, 0)
        let counts = TokenCounts(
            input: usage.input_tokens ?? 0,
            output: usage.output_tokens ?? 0,
            cacheWrite5m: write5m,
            cacheWrite1h: write1h,
            cacheRead: usage.cache_read_input_tokens ?? 0
        )
        guard !counts.isZero else { return nil }

        let key: String? = if let id = message.id, let request = decoded.requestId { "\(id):\(request)" } else { nil }
        return UsageEvent(timestamp: timestamp, model: model, counts: counts, dedupKey: key)
    }
}

/// Codex: `~/.codex/sessions/**/rollout-*.jsonl` (später `archived_sessions/`).
/// `token_count`-Ereignisse tragen kumulierte Summen; gezählt wird die Differenz
/// zum vorherigen Stand derselben Datei – robust gegen wiederholte Ereignisse.
enum CodexLogParser {
    static let markers = [Data(#""token_count""#.utf8), Data(#""turn_context""#.utf8), Data(#""session_meta""#.utf8)]

    /// Zustand je Datei, wird mit dem Lese-Offset gespeichert.
    struct FileState: Codable, Equatable {
        var model: String?
        var lastTotal: Totals?
        /// Kontoschlüssel aus `session_meta.creator_account_id`, nur als Hash.
        var account: String?
    }

    struct Totals: Codable, Equatable {
        var input_tokens: Int?
        var cached_input_tokens: Int?
        var cache_write_input_tokens: Int?
        var output_tokens: Int?

        var input: Int { input_tokens ?? 0 }
        var cached: Int { cached_input_tokens ?? 0 }
        var cacheWrite: Int { cache_write_input_tokens ?? 0 }
        var output: Int { output_tokens ?? 0 }

        func isAtLeast(_ other: Totals) -> Bool {
            input >= other.input && cached >= other.cached && cacheWrite >= other.cacheWrite && output >= other.output
        }
    }

    private struct Line: Decodable {
        struct Payload: Decodable {
            struct Info: Decodable {
                var total_token_usage: Totals?
                var last_token_usage: Totals?
            }
            var type: String?
            var model: String?
            var info: Info?
            var creator_account_id: String?
        }
        var type: String?
        var timestamp: String?
        var payload: Payload?
    }

    static func parse(_ line: Data, state: inout FileState) -> UsageEvent? {
        guard markers.contains(where: { line.range(of: $0) != nil }),
              let decoded = try? JSONDecoder().decode(Line.self, from: line),
              let payload = decoded.payload
        else { return nil }

        if decoded.type == "session_meta" {
            // Erste Zeile jeder Sitzung; nennt das Konto, unter dem Codex lief (undokumentiert).
            if let id = payload.creator_account_id, let key = UsageAccountKey.codex(accountID: id) { state.account = key }
            return nil
        }
        if decoded.type == "turn_context" {
            if let model = payload.model, !model.isEmpty { state.model = model }
            return nil
        }
        guard decoded.type == "event_msg", payload.type == "token_count",
              let total = payload.info?.total_token_usage,
              let timestamp = decoded.timestamp.flatMap(Timestamp.parse)
        else { return nil }

        let delta: Totals
        if let last = state.lastTotal, total.isAtLeast(last) {
            delta = Totals(
                input_tokens: total.input - last.input,
                cached_input_tokens: total.cached - last.cached,
                cache_write_input_tokens: total.cacheWrite - last.cacheWrite,
                output_tokens: total.output - last.output
            )
        } else if state.lastTotal != nil {
            // Zähler zurückgesetzt (z. B. Kontext komprimiert): nur den letzten Turn zählen.
            delta = payload.info?.last_token_usage ?? total
        } else {
            delta = total
        }
        state.lastTotal = total

        // OpenAI zählt Cache-Reads als Teil des Inputs; hier getrennt ausweisen.
        let counts = TokenCounts(
            input: max(delta.input - delta.cached - delta.cacheWrite, 0),
            output: delta.output,
            cacheWrite5m: delta.cacheWrite,
            cacheWrite1h: 0,
            cacheRead: delta.cached
        )
        guard !counts.isZero else { return nil }
        return UsageEvent(timestamp: timestamp, model: state.model ?? "codex", counts: counts, dedupKey: nil)
    }
}

enum Timestamp {
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()
    private static let lock = NSLock()

    static func parse(_ string: String) -> Date? {
        lock.withLock { fractional.date(from: string) ?? plain.date(from: string) }
    }
}
