import Foundation
import TokenStatsCore

/// Claude Code: OAuth-Token aus Schlüsselbund bzw. `~/.claude/.credentials.json`
/// → `api.anthropic.com/api/oauth/usage`. Weitere Konten über `CLAUDE_CONFIG_DIR`:
/// Dienst `Claude Code-credentials-<hash>`, Datei `<ordner>/.credentials.json`.
///
/// Das Token wird nur gelesen und nie erneuert: Ein Refresh rotiert das
/// Refresh-Token, und ohne Zurückschreiben wäre Claude Code danach abgemeldet.
/// Läuft es ab, erneuert Claude Code es beim nächsten Start selbst – aber nur die CLI:
/// Die Desktop-App meldet ihre Claude-Code-Sitzungen über eigene Zugangsdaten an und
/// lässt diesen Eintrag liegen (Token lebt 8 h).
struct ClaudeProvider: UsageProvider {
    let kind = "claude"
    let displayName = "Claude"
    let source: AccountSource

    static let usageURL = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    static let keychainService = "Claude Code-credentials"
    static let hint = "»claude« im Terminal einmal starten – die Desktop-App erneuert dieses Token nicht."
    static let loginHint = "»claude auth login« im Terminal ausführen. Die Desktop-App hat eine eigene Anmeldung."

    /// `configDirectory` = `CLAUDE_CONFIG_DIR` eines weiteren Kontos; `nil` = Standardkonto.
    init(configDirectory: URL? = nil, origin: AccountSource.Origin = .detected) {
        let folder = configDirectory?.standardizedFileURL
        var source = AccountSource(folder: folder, origin: folder == nil ? .standard : origin)
        if let account = Self.readAccount(Self.globalConfig(folder)) {
            source.identity = account.uuid
            source.usageKey = account.uuid.flatMap {
                UsageAccountKey.claude(accountUuid: $0, organizationUuid: account.organization)
            }
            source.email = account.email
            source.name = account.name
        }
        self.source = source
    }

    var id: String {
        guard let folder = source.folder else { return kind }
        return "\(kind)@\(FolderHash.of(folder.path))"
    }

    private var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    private var configDirectory: URL { source.folder ?? home.appending(path: ".claude") }
    private var credentialsFile: URL { configDirectory.appending(path: ".credentials.json") }
    /// Logs dieses Kontos, für die Verbrauchsseite.
    var projectsDirectory: URL { configDirectory.appending(path: "projects") }

    /// Mit `CLAUDE_CONFIG_DIR` hängt Claude Code den Hash des Ordnerpfads an den Dienst an.
    /// Steht in der Variable ein Schrägstrich am Ende, ändert sich der Hash – beide probieren.
    var keychainServices: [String] {
        guard let folder = source.folder else { return [Self.keychainService] }
        return [folder.path, folder.path + "/"].map { "\(Self.keychainService)-\(FolderHash.of($0))" }
    }

    /// `~/.claude.json` beim Standardkonto, sonst `<ordner>/.claude.json`.
    static func globalConfig(_ folder: URL?) -> URL {
        folder?.appending(path: ".claude.json")
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude.json")
    }

    /// Hinweise nennen beim zweiten Konto den Ordner – ein schlichtes `claude` erneuert nur das Standardkonto.
    private var refreshHint: String {
        guard let folder = source.folderDisplay else { return Self.hint }
        return "»CLAUDE_CONFIG_DIR=\(folder) claude« im Terminal einmal starten."
    }

    private var signInHint: String {
        guard let folder = source.folderDisplay else { return Self.loginHint }
        return "»CLAUDE_CONFIG_DIR=\(folder) claude auth login« im Terminal ausführen."
    }

    func isInstalled() -> Bool {
        FileManager.default.fileExists(atPath: configDirectory.path)
    }

    func fetch() async throws -> ProviderSnapshot {
        let keychain = keychainServices.lazy.compactMap { Keychain.password(service: $0) }.first
        // Abgemeldet heißt abgemeldet: Die Datei ist dann nur ein veralteter Rest.
        if let keychain, Self.isSignedOut(keychain) { throw ProviderError.notLoggedIn(hint: signInHint) }
        guard let credentials = loadCredentials(keychain: keychain) else {
            throw ProviderError.notLoggedIn(hint: signInHint)
        }
        if let expiresAt = credentials.expiresAt, expiresAt < .now {
            throw ProviderError.tokenExpired(hint: refreshHint)
        }
        let data = try await HTTP.getJSON(
            Self.usageURL,
            headers: [
                "Authorization": "Bearer \(credentials.accessToken)",
                "anthropic-beta": "oauth-2025-04-20",
            ],
            expiredHint: refreshHint
        )
        var snapshot = try Self.parse(data)
        snapshot.account = AccountInfo(name: accountName(), plan: credentials.plan)
        return snapshot
    }

    // MARK: Zugangsdaten

    struct Credentials {
        var accessToken: String
        var expiresAt: Date?
        var plan: String?
    }

    /// Schlüsselbund und Datei lesen, die länger gültige Quelle gewinnt.
    /// Auf macOS ist der Schlüsselbund maßgeblich; die Datei kann veraltet sein.
    private func loadCredentials(keychain: Data?) -> Credentials? {
        let candidates = [keychain, try? Data(contentsOf: credentialsFile)]
            .compactMap { $0 }
            .compactMap(Self.parseCredentials)
        return candidates.max { ($0.expiresAt ?? .distantPast) < ($1.expiresAt ?? .distantPast) }
    }

    /// Nach `/logout` oder gescheiterter Erneuerung lässt Claude Code den Eintrag stehen,
    /// leert aber die Tokens (`accessToken` "", `expiresAt` 0).
    static func isSignedOut(_ data: Data) -> Bool {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any]
        else { return false }
        return (oauth["accessToken"] as? String ?? "").isEmpty
    }

    static func parseCredentials(_ data: Data) -> Credentials? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let oauth = root["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty
        else { return nil }
        let expiresAt = (oauth["expiresAt"] as? Double).map { Date(timeIntervalSince1970: $0 / 1000) }
        return Credentials(
            accessToken: token,
            expiresAt: expiresAt,
            plan: planName(subscription: oauth["subscriptionType"] as? String, tier: oauth["rateLimitTier"] as? String)
        )
    }

    /// "max" + "default_claude_max_20x" → "Max 20×"
    static func planName(subscription: String?, tier: String?) -> String? {
        guard let subscription, !subscription.isEmpty else { return nil }
        var name = subscription.prefix(1).uppercased() + subscription.dropFirst()
        if let tier, let match = tier.firstMatch(of: /_(\d+)x$/) {
            name += " \(match.1)×"
        }
        return name
    }

    /// Anzeigename aus `~/.claude.json` bzw. `<ordner>/.claude.json` (Kontodaten, keine Zugangsdaten).
    private func accountName() -> String? {
        guard let account = Self.readAccount(Self.globalConfig(source.folder)) else { return nil }
        let name = account.name ?? account.email
        return name?.isEmpty == false ? name : nil
    }

    struct Account: Equatable {
        var uuid: String?
        var organization: String? = nil
        var email: String?
        var name: String?
    }

    static func readAccount(_ file: URL) -> Account? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        return parseAccount(data)
    }

    static func parseAccount(_ data: Data) -> Account? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let account = root["oauthAccount"] as? [String: Any]
        else { return nil }
        func text(_ key: String) -> String? {
            (account[key] as? String).flatMap { $0.isEmpty ? nil : $0 }
        }
        return Account(uuid: text("accountUuid"), organization: text("organizationUuid"),
                       email: text("emailAddress"), name: text("displayName"))
    }

    // MARK: Antwort

    private struct Response: Decodable {
        struct Window: Decodable {
            var utilization: Double?
            var resets_at: String?
        }
        struct ScopedLimit: Decodable {
            struct Scope: Decodable {
                struct Model: Decodable { var display_name: String? }
                var model: Model?
            }
            var kind: String?
            var percent: Double?
            var resets_at: String?
            var scope: Scope?
        }
        struct Extra: Decodable {
            var is_enabled: Bool?
            var monthly_limit: Double?
            var used_credits: Double?
            var currency: String?
            var decimal_places: Int?

            enum CodingKeys: String, CodingKey {
                case is_enabled, monthly_limit, used_credits, currency, decimal_places
            }

            /// Währung und Stellenzahl sind Zusatzangaben: Ein falscher Typ verwirft nur sie
            /// (Anzeige dann in „$“ mit zwei Stellen), nicht die ganze Antwort mit ihren Limits.
            init(from decoder: Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                is_enabled = try container.decodeIfPresent(Bool.self, forKey: .is_enabled)
                monthly_limit = try container.decodeIfPresent(Double.self, forKey: .monthly_limit)
                used_credits = try container.decodeIfPresent(Double.self, forKey: .used_credits)
                currency = try? container.decodeIfPresent(String.self, forKey: .currency)
                decimal_places = try? container.decodeIfPresent(Int.self, forKey: .decimal_places)
            }
        }
        var five_hour: Window?
        var seven_day: Window?
        var seven_day_opus: Window?
        var seven_day_sonnet: Window?
        var limits: [ScopedLimit]?
        var extra_usage: Extra?
    }

    static func parse(_ data: Data, now: Date = .now) throws -> ProviderSnapshot {
        guard let response = try? JSONDecoder().decode(Response.self, from: data)
        else { throw ProviderError.badResponse }

        let week: TimeInterval = 7 * 24 * 3600
        func window(_ id: String, _ name: String, _ note: String, _ source: Response.Window?, length: TimeInterval) -> LimitWindow? {
            guard let source, let utilization = source.utilization else { return nil }
            return LimitWindow(
                id: id, name: name, scopeNote: note,
                percent: utilization / 100,
                resetsAt: source.resets_at.flatMap(parseDate),
                windowLength: length
            )
        }

        // Seit 04.11.2026 fehlt `five_hour` (null): dann entfällt die Zeile „Session“.
        var windows = [
            window("session", "Session", "5 h", response.five_hour, length: 5 * 3600),
            window("week", "Woche", "7 d, alle Modelle", response.seven_day, length: week),
            window("opus", "Opus", "Wochenlimit", response.seven_day_opus, length: week),
            window("sonnet", "Sonnet", "Wochenlimit", response.seven_day_sonnet, length: week),
        ].compactMap { $0 }

        // Fehlt `seven_day`, kommt die Woche aus `limits` (`weekly_all`).
        if !windows.contains(where: { $0.id == "week" }),
           let all = response.limits?.first(where: { $0.kind == "weekly_all" && $0.percent != nil }),
           let percent = all.percent {
            let index = windows.firstIndex { $0.id != "session" } ?? windows.endIndex
            windows.insert(LimitWindow(
                id: "week", name: "Woche", scopeNote: "7 d, alle Modelle",
                percent: percent / 100, resetsAt: all.resets_at.flatMap(parseDate), windowLength: week
            ), at: index)
        }

        // Neuere Antworten führen Modell-Limits zusätzlich in `limits`.
        for limit in response.limits ?? [] where limit.kind == "weekly_scoped" {
            guard let name = limit.scope?.model?.display_name, !name.isEmpty,
                  let percent = limit.percent,
                  !windows.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
            else { continue }
            windows.append(LimitWindow(
                id: "model-\(name.lowercased())", name: name, scopeNote: "Wochenlimit",
                percent: percent / 100, resetsAt: limit.resets_at.flatMap(parseDate), windowLength: week
            ))
        }

        // Kein einziges Limit: Form unbekannt, nicht leer anzeigen.
        guard !windows.isEmpty else { throw ProviderError.badResponse }

        var extras: [ExtraValue] = []
        if let extra = response.extra_usage, extra.is_enabled == true,
           let limit = extra.monthly_limit, limit > 0 {
            let used = extra.used_credits ?? 0
            func text(_ minor: Double) -> String {
                Format.amount(minor: minor, currency: extra.currency, decimals: extra.decimal_places)
            }
            extras.append(ExtraValue(id: "extra", text: "Extra \(text(used)) / \(text(limit))"))
        }

        return ProviderSnapshot(account: nil, windows: windows, extras: extras, fetchedAt: now)
    }

    private static func parseDate(_ string: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return withFraction.date(from: string) ?? ISO8601DateFormatter().date(from: string)
    }
}
