import Foundation

/// App Group, über die die App den Widgets ihren Stand gibt; der Container liegt unter
/// `~/Library/Group Containers/<Kennung>/`. Die Kennung trägt die Team-ID der Signatur
/// (`APP_GROUP` in project.yml) und steht in der Info.plist von App und Erweiterung: macOS
/// lässt nur Apps desselben Teams an den Container, und `group.`-Kennungen verlangen ein
/// Provisioning-Profil. Debug-Builds haben eine eigene Kennung (`….debug`), damit sie den
/// Container des Release nicht überschreiben.
///
/// Ad hoc signierte Builds haben kein Team, die Info.plist trägt dann nur `.de.mahype.…`.
/// Dann gibt es bewusst keine Kennung (kein Rückfall auf die Release-Gruppe): Die Datei
/// bleibt ungeschrieben, die Widgets zeigen „Token Stats öffnen“, und die Konsole sagt warum.
public enum AppGroup {
    public static let infoKey = "TokenStatsAppGroup"

    public static let identifier: String? = {
        let raw = Bundle.main.object(forInfoDictionaryKey: infoKey)
        guard let value = resolve(raw) else {
            NSLog("Token Stats: keine App Group (%@ = %@) – Build ohne Team-Signatur? Widgets bekommen keine Daten.",
                  infoKey, String(describing: raw ?? "fehlt"))
            return nil
        }
        return value
    }()

    /// Die Kennung aus der Info.plist, falls sie vollständig ist – nicht leer, kein
    /// unaufgelöstes `$(…)` und kein fehlendes Team-Präfix.
    public static func resolve(_ raw: Any?) -> String? {
        guard let value = (raw as? String)?.trimmingCharacters(in: .whitespaces), !value.isEmpty,
              !value.hasPrefix("."), !value.contains("$") else { return nil }
        return value
    }

    public static var containerURL: URL? {
        identifier.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }
}

/// Alles, was die Widgets zeigen, fertig gerechnet: Limits je Anbieter und der Verbrauch je
/// Zeitraum. Die App schreibt die Datei nach jeder Änderung, die Erweiterung liest sie nur –
/// sie fragt keine Endpunkte ab, liest keine Zugangsdaten und öffnet kein `usage.sqlite`.
public struct WidgetSnapshot: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let fileName = "widgets.json"

    /// Ein Konto eines Anbieters (SPEC §6 „Mehrere Konten“); bei einem Konto je Anbieter
    /// ist `id` die Anbieter-ID, sonst `claude@<hash>`.
    public struct Provider: Codable, Equatable, Sendable, Identifiable {
        public var id: String
        /// Titel wie im Tab: „Claude“ oder „Claude · frank“.
        public var name: String
        public var snapshot: ProviderSnapshot?
        public var isRateLimited: Bool
        /// Fehler oder Hinweis der App, z. B. „Anmeldung abgelaufen“.
        public var message: String?
        /// Anbieter-ID und -Name; fehlen in Dateien von vor den Konten, dann gilt `id` bzw. `name`.
        public var kind: String?
        public var kindName: String?

        public init(id: String, name: String, snapshot: ProviderSnapshot?, isRateLimited: Bool = false, message: String? = nil,
                    kind: String? = nil, kindName: String? = nil) {
            self.id = id
            self.name = name
            self.snapshot = snapshot
            self.isRateLimited = isRateLimited
            self.message = message
            self.kind = kind
            self.kindName = kindName
        }

        public var providerKind: String { kind ?? id }
        public var providerName: String { kindName ?? name }
    }

    public struct Usage: Codable, Equatable, Sendable {
        public var provider: String
        public var period: UsagePeriod
        public var summary: UsageSummary

        public init(provider: String, period: UsagePeriod, summary: UsageSummary) {
            self.provider = provider
            self.period = period
            self.summary = summary
        }
    }

    public var version: Int
    public var writtenAt: Date
    /// Name des Macs, von dem der Stand kommt – gesetzt, wenn er über iCloud kam (Issue #11).
    public var machine: String?
    /// Einstellung „API-Vergleichswert in Geld anzeigen“ – aus heißt: nur Tokens.
    public var showMoney: Bool
    /// Installierte Anbieter, alphabetisch wie die Tabs.
    public var providers: [Provider]
    public var usage: [Usage]
    /// Letzte bekannte Titel aller Konten, auch ausgeblendeter und entfernter, Konto-ID → Titel.
    /// Damit nennt die Widget-Auswahl ein verschwundenes Konto beim Namen statt `claude@…`.
    /// Optional: Dateien von vor den Konten bleiben lesbar.
    public var accountNames: [String: String]?

    public init(writtenAt: Date = .now, machine: String? = nil, showMoney: Bool, providers: [Provider], usage: [Usage],
                accountNames: [String: String]? = nil) {
        version = Self.currentVersion
        self.writtenAt = writtenAt
        self.machine = machine
        self.showMoney = showMoney
        self.providers = providers
        self.usage = usage
        self.accountNames = accountNames
    }

    // MARK: Abfragen

    /// Das Konto mit dieser ID. Eine Anbieter-ID (`claude`) ist die des Standardkontos;
    /// `claude@knappstes` ist das knappste Konto des Anbieters (`LimitsAccounts`).
    /// Ist das Standardkonto ausgeblendet, weicht `claude` auf das knappste Konto des Anbieters
    /// aus (Sven, Antwort auf die offenen Fragen zu PR #5). Fehlt ein weiteres Konto
    /// (`claude@<hash>`, ausgeblendet oder Ordner weg), ist das Ergebnis `nil` – das Widget
    /// nennt es dann beim Namen, statt still ein anderes zu zeigen.
    public func provider(_ id: String) -> Provider? {
        if let exact = providers.first(where: { $0.id == id }) { return exact }
        let kind = LimitsAccounts.tightestKind(id) ?? (id.contains("@") ? nil : id)
        guard let kind else { return nil }
        return providers.filter { $0.providerKind == kind }.enumerated().max { a, b in
            let pa = a.element.snapshot?.tightestWindow?.percent ?? -1, pb = b.element.snapshot?.tightestWindow?.percent ?? -1
            return pa != pb ? pa < pb : a.offset > b.offset
        }?.element
    }

    /// Zeigt `id` gerade ein anderes Konto als das gewählte – „knappstes Konto“ oder ein
    /// ausgeblendetes Standardkonto, für das das knappste einspringt?
    public func showsTightestInstead(of id: String) -> Bool {
        if LimitsAccounts.tightestKind(id) != nil { return true }
        return !id.contains("@") && id != LimitsAccounts.tightestID
            && !providers.contains { $0.id == id } && provider(id) != nil
    }

    /// Anzeigename eines Anbieters ohne Konto, für den Verbrauch.
    public func providerName(kind: String) -> String? {
        providers.first { $0.providerKind == kind }?.providerName
    }

    /// Das knappste Limit über alle Anbieter.
    public var tightest: (provider: Provider, window: LimitWindow)? {
        providers.compactMap { provider -> (Provider, LimitWindow)? in
            provider.snapshot?.tightestWindow.map { (provider, $0) }
        }.max { $0.1.percent < $1.1.percent }
    }

    /// Verbrauch eines Anbieters oder – bei `nil` – aller Anbieter zusammen.
    public func summary(provider: String?, period: UsagePeriod) -> UsageSummary? {
        let matching = usage.filter { $0.period == period && (provider == nil || $0.provider == provider) }
        guard !matching.isEmpty else { return nil }
        return UsageSummary.merged(matching.map(\.summary))
    }

    // MARK: Datei

    public static var fileURL: URL? {
        AppGroup.containerURL?.appending(path: fileName)
    }

    /// `nil`, wenn die App noch nie geschrieben hat oder das Format nicht passt.
    public static func load(from url: URL? = fileURL) -> WidgetSnapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }

    /// Was die Widgets zeigen: auf dem Mac die Datei der App, auf dem iPhone der zuletzt
    /// übertragene Mac aus dem iCloud-Cache.
    public static func loadForWidgets() -> WidgetSnapshot? {
        #if os(macOS)
        load()
        #else
        SnapshotCache.load().first
        #endif
    }

    public func write(to url: URL? = fileURL) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try jsonData().write(to: url, options: .atomic)
    }

    static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }

    public static func decode(_ data: Data) -> WidgetSnapshot? {
        guard let snapshot = try? decoder.decode(WidgetSnapshot.self, from: data),
              snapshot.version == currentVersion else { return nil }
        return snapshot
    }

    public func jsonData() throws -> Data {
        try Self.encoder.encode(self)
    }
}

/// Stand mehrerer Macs auf dem iPhone, aus iCloud geholt und für App und Widgets in der App
/// Group abgelegt – neuester Stand zuerst.
public enum SnapshotCache {
    public static let fileName = "machines.json"

    public static var fileURL: URL? {
        AppGroup.containerURL?.appending(path: fileName)
    }

    public static func load(from url: URL? = fileURL) -> [WidgetSnapshot] {
        guard let url, let data = try? Data(contentsOf: url),
              let machines = try? WidgetSnapshot.decoder.decode([WidgetSnapshot].self, from: data) else { return [] }
        return machines.filter { $0.version == WidgetSnapshot.currentVersion }.sorted { $0.writtenAt > $1.writtenAt }
    }

    public static func write(_ machines: [WidgetSnapshot], to url: URL? = fileURL) throws {
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try WidgetSnapshot.encoder.encode(machines).write(to: url, options: .atomic)
    }
}

/// `tokenstats://`-Links, mit denen ein Widget die App öffnet.
public enum WidgetLink {
    public static let scheme = "tokenstats"

    public enum Page: String, Sendable {
        case limits, usage
    }

    public struct Target: Equatable, Sendable {
        public var page: Page
        public var provider: String?
        public var period: UsagePeriod?

        public init(page: Page, provider: String? = nil, period: UsagePeriod? = nil) {
            self.page = page
            self.provider = provider
            self.period = period
        }
    }

    public static func url(_ target: Target) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = target.page.rawValue
        var items: [URLQueryItem] = []
        if let provider = target.provider { items.append(URLQueryItem(name: "provider", value: provider)) }
        if let period = target.period { items.append(URLQueryItem(name: "period", value: period.rawValue)) }
        components.queryItems = items.isEmpty ? nil : items
        return components.url!
    }

    public static func parse(_ url: URL) -> Target? {
        guard url.scheme == scheme,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let page = components.host.flatMap(Page.init(rawValue:)) else { return nil }
        let query = components.queryItems ?? []
        return Target(
            page: page,
            provider: query.first { $0.name == "provider" }?.value,
            period: query.first { $0.name == "period" }?.value.flatMap(UsagePeriod.init(rawValue:))
        )
    }
}
