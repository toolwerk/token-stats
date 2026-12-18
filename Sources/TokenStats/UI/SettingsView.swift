import AppKit
import SwiftUI
import TokenStatsCore

/// Einstellungsfenster (SPEC §4), nach dem Designer-Entwurf „Einstellungen aufräumen“ vom
/// 17.12.2026: Anzeige, Daten, iPhone, Updates, dann die Kontenabschnitte. Was man zum Bedienen
/// braucht, steht in der Zeile; Hintergrund steht im ⓘ-Popover, Zustände als Sekundärzeile.
struct SettingsView: View {
    @Bindable var settings: AppSettings
    let store: UsageStore
    let consumption: ConsumptionStore
    @Bindable var updater: Updater

    @State private var launchAtLogin = false

    private let intervals: [TimeInterval] = [300, 600, 900, 1800, 3600]

    var body: some View {
        Form {
            Section("Anzeige") {
                Picker("Menüleiste", selection: $settings.menuBarMode) {
                    ForEach(MenuBarMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)

                Picker("Angezeigter Wert", selection: $settings.fixedWindow) {
                    Text("Knappstes Limit").tag(String?.none)
                    Divider()
                    ForEach(windowChoices, id: \.key) { choice in
                        Text(choice.label).tag(Optional(choice.key))
                    }
                }

                // Checkboxen (Sven, 17.12.2026): Kästchen links, Text rechts.
                Toggle("Zustandsfarbe im Icon verwenden", isOn: $settings.useStateColor)
                    .toggleStyle(.checkbox)
                Toggle("API-Vergleichswert in Geld anzeigen", isOn: $settings.showMoney)
                    .toggleStyle(.checkbox)
                Toggle("Bei Anmeldung starten", isOn: $launchAtLogin)
                    .toggleStyle(.checkbox)
                    .onChange(of: launchAtLogin) { _, newValue in
                        settings.launchAtLogin = newValue
                        launchAtLogin = settings.launchAtLogin
                    }
            }

            // „Verbrauch“ und „Aktualisierung“ zusammengelegt (Entwurf E2).
            Section("Daten") {
                LabeledContent {
                    Picker("Stichtag des Abos", selection: $settings.billingDay) {
                        ForEach(1...31, id: \.self) { Text("\($0).").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                } label: {
                    HelpLabel("Stichtag des Abos",
                              help: SettingsHelp.billingDay)
                }
                .onChange(of: settings.billingDay) { consumption.refresh() }

                LabeledContent {
                    Picker("Abfrageintervall", selection: $settings.refreshInterval) {
                        ForEach(intervals, id: \.self) { Text("\(Int($0 / 60)) Min.").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                } label: {
                    HelpLabel("Abfrageintervall",
                              help: SettingsHelp.interval)
                }
            }

            Section("iPhone") {
                // Nur der Schalter wird grau, nicht die Zeile: Der Grund bleibt voll lesbar und
                // das ⓘ bedienbar (Entwurf, Abschnitt 3).
                SwitchRow("Stand nach iCloud übertragen",
                          isOn: $settings.cloudSync,
                          enabled: SnapshotCloud.isEntitled,
                          detail: SnapshotCloud.isEntitled
                              ? "Für die Token-Stats-App auf dem iPhone"
                              : "Nicht verfügbar: Dieser Build hat keine iCloud-Berechtigung.",
                          help: SettingsHelp.cloud)
            }

            Section("Updates") {
                SwitchRow("Automatisch nach Updates suchen",
                          isOn: $updater.automaticallyChecks,
                          enabled: updater.isAvailable,
                          detail: nil,
                          help: SettingsHelp.updates)
                LabeledContent {
                    Button("Jetzt suchen") { updater.checkNow() }
                        .disabled(!updater.isAvailable)
                } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Version \(Self.version)")
                        Text(lastCheckText).hint()
                    }
                }
            }

            AccountsSections(settings: settings, store: store) {
                store.reloadAccounts()
                store.refresh(manual: false)
                consumption.refresh()
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        // So hoch wie der Inhalt, höchstens so hoch wie der Bildschirm – bei vielen Konten
        // scrollt das Formular mit normaler Scrollleiste (Entwurf „Viele Konten“).
        .frame(maxHeight: Self.maxHeight)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { launchAtLogin = settings.launchAtLogin }
    }

    /// Nur für Bilder (Debug): ganze Höhe statt Bildschirmhöhe.
    nonisolated(unsafe) static var heightLimit: CGFloat?

    private static var maxHeight: CGFloat {
        if let heightLimit { return heightLimit }
        return max((NSScreen.main?.visibleFrame.height ?? 800) - 80, 400)
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// Sekundärzeile unter „Version“: letzte Suche, im Debug-Build der Grund für die graue Zeile.
    private var lastCheckText: String {
        guard updater.isAvailable else { return "In Debug-Builds abgeschaltet." }
        return updater.lastCheck.map { "Zuletzt gesucht \(Format.ago($0))." } ?? "Noch nicht gesucht."
    }

    /// Alle bekannten Limits als „Claude · Woche“ bzw. „Claude · frank · Woche“.
    private var windowChoices: [(key: String, label: String)] {
        store.sortedProviders.flatMap { provider in
            (store.states[provider.id]?.snapshot?.windows ?? []).map {
                (key: "\(provider.id)/\($0.id)", label: "\(store.title(for: provider)) · \($0.name)")
            }
        }
    }
}

/// Kontenabschnitte „Claude-Konten“, „Codex-Konten“, „Weitere Anbieter“ (SPEC §6 „Mehrere
/// Konten je Anbieter“, Entwurf „Einstellungen aufräumen“ vom 17.12.2026): Checkbox, Herkunft
/// als Text, ⋯-Menü (Bezeichnung ändern, Im Finder zeigen, Entfernen), E-Mail und Ordner in
/// einer Sekundärzeile, Fehler als Satz in der Zeile. Wirkt sofort.
struct AccountsSections: View {
    @Bindable var settings: AppSettings
    let store: UsageStore
    /// Nach jeder Änderung: Konten neu suchen, Verbrauch neu einlesen.
    let changed: () -> Void

    /// Konto, dessen Bezeichnung gerade bearbeitet wird.
    @State private var editing: String?
    @State private var draft = ""

    init(settings: AppSettings, store: UsageStore, editing: String? = nil, draft: String = "",
         changed: @escaping () -> Void) {
        self.settings = settings
        self.store = store
        self.changed = changed
        _editing = State(initialValue: editing)
        _draft = State(initialValue: draft)
    }

    var body: some View {
        let claude = entries(.claude)
        let codex = entries(.codex)
        Group {
            if claude.isEmpty && codex.isEmpty {
                Section("Konten") { emptyState }
            } else {
                kindSection(.claude, claude)
                kindSection(.codex, codex)
            }
            let others = store.entries.filter { AccountDiscovery.FolderKind(rawValue: $0.provider.kind) == nil && $0.provider.isInstalled() }
            if !others.isEmpty {
                Section {
                    ForEach(others, id: \.id) { entry in
                        Toggle(entry.provider.displayName, isOn: visibility(entry.provider))
                            .toggleStyle(.checkbox)
                            .help("Anzeigen")
                    }
                } header: {
                    Text("Weitere Anbieter")
                } footer: {
                    Text("Eine Quelle je Rechner, keine weiteren Konten möglich.")
                        .hint()
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        #if DEBUG
        .onAppear {
            // Für Bilder des offenen Feldes: TOKENSTATS_DEMO_EDIT=<Konto-ID>, nur mit Demo-Konten.
            if store.isDemo, let id = ProcessInfo.processInfo.environment["TOKENSTATS_DEMO_EDIT"],
               let provider = store.provider(id: id) {
                draft = ProcessInfo.processInfo.environment["TOKENSTATS_DEMO_EDIT_TEXT"] ?? store.customLabel(provider.id) ?? ""
                editing = provider.id
            }
        }
        #endif
    }

    /// Einträge eines Anbieters: das Standardkonto nur, wenn es da ist; Ordner „von Hand“
    /// immer, auch wenn sie fehlen oder doppelt sind – sonst ließen sie sich nicht entfernen.
    func entries(_ kind: AccountDiscovery.FolderKind) -> [AccountEntry] {
        store.entries.filter { entry in
            guard entry.provider.kind == kind.rawValue else { return false }
            return entry.status != .ok || entry.provider.isInstalled()
        }
    }

    // MARK: Abschnitte

    func kindSection(_ kind: AccountDiscovery.FolderKind, _ entries: [AccountEntry]) -> some View {
        Section("\(kind.displayName)-Konten") {
            ForEach(entries.filter { !$0.isDuplicate }, id: \.id) { accountRow($0, kind: kind) }
            ForEach(entries.filter(\.isDuplicate), id: \.id) { duplicateRow($0, kind: kind) }
            LabeledContent {
                addButton(kind)
            } label: {
                HelpLabel(entries.isEmpty ? "Konto" : "Weiteres Konto") { addHelp(kind) }
            }
        }
    }

    /// Inhalt des ⓘ an „Weiteres Konto“: nur der Befehl dieses Anbieters, mit Kopieren-Knopf.
    func addHelp(_ kind: AccountDiscovery.FolderKind) -> some View {
        let command = Self.exampleCommand(kind)
        return VStack(alignment: .leading, spacing: 8) {
            Text("Weitere Konten legst du mit eigenem Ordner an:")
            HStack(alignment: .top, spacing: 6) {
                CommandRow(command: command)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    SettingsCopy.copy(command)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("Befehl kopieren")
                .accessibilityLabel("Befehl kopieren")
            }
            Text(verbatim: "Ordner wie ~/\(kind.standardFolder)-2 findet Token Stats selbst. Ausgeblendete Konten werden nicht abgefragt.")
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// `CLAUDE_CONFIG_DIR=~/.claude-2 claude` bzw. `CODEX_HOME=~/.codex-2 codex`.
    static func exampleCommand(_ kind: AccountDiscovery.FolderKind) -> String {
        "\(kind.variable)=~/\(kind.standardFolder)-2 \(kind.rawValue)"
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Noch kein Konto gefunden").font(.headline)
            Text("Melde dich in Claude Code oder Codex an. Liegt eine Anmeldung in einem anderen Ordner, füge ihn hier hinzu.")
                .hint()
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                // Hier stehen beide Knöpfe nebeneinander, darum mit Anbieter im Text.
                Button("Claude-Ordner hinzufügen …") { addFolder(.claude) }
                Button("Codex-Ordner hinzufügen …") { addFolder(.codex) }
            }
            .padding(.top, 4)
        }
    }

    private func addButton(_ kind: AccountDiscovery.FolderKind) -> some View {
        Button("Ordner hinzufügen …") { addFolder(kind) }
            .accessibilityLabel("\(kind.displayName)-Ordner hinzufügen")
    }

    // MARK: Zeilen

    /// Kontozeile: Kopf mit Checkbox, Herkunft und ⋯-Menü; darunter E-Mail und Ordner und,
    /// falls nötig, ein Hinweis – alles an der Kante des Namens.
    func accountRow(_ entry: AccountEntry, kind: AccountDiscovery.FolderKind) -> some View {
        let provider = entry.provider
        let missing = entry.status == .missingFolder
        let name = store.label(for: provider) ?? provider.displayName
        // Beim Bearbeiten beginnen Feld, Hinweis und E-Mail-Zeile an einer Kante (Designer-Runde 1,
        // PR #12); sonst stehen die Angaben unter dem Namen, neben der Checkbox.
        let indent: CGFloat = editing == provider.id ? 0 : 20
        return VStack(alignment: .leading, spacing: 3) {
            if editing == provider.id {
                editor(provider)
            } else {
                HStack(alignment: .center, spacing: 8) {
                    if missing {
                        // Deaktivierte Checkbox ohne Haken; der Name daneben bleibt in Primärfarbe
                        // lesbar (ausgegraut hätte er nur etwa 2:1 Kontrast).
                        HStack(spacing: 6) {
                            Toggle("Anzeigen", isOn: visibility(provider))
                                .toggleStyle(.checkbox)
                                .labelsHidden()
                                .disabled(true)
                                .accessibilityLabel(Text(name))
                            Text(name)
                                .foregroundStyle(.primary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } else {
                        Toggle(isOn: visibility(provider)) {
                            Text(name).fixedSize(horizontal: false, vertical: true)
                        }
                        .toggleStyle(.checkbox)
                        .help("Anzeigen")
                    }
                    Spacer(minLength: 8)
                    Text(provider.source.origin.settingsLabel)
                        .hint()
                        .fixedSize()
                    rowMenu(provider, kind: kind, name: name, canRename: !missing, missing: missing)
                }
            }
            detailLine(email: provider.source.email ?? store.states[provider.id]?.snapshot?.account?.name,
                       provider: provider, kind: kind)
                .padding(.leading, indent)
            switch entry.status {
            case .missingFolder:
                notice("exclamationmark.triangle", UsageStore.missingFolderShort(hidden: store.isHidden(provider.id)),
                       Severity.crit.textColor)
                    .help(UsageStore.missingFolderHint(hidden: false))
                    .padding(.leading, indent)
            case .notSignedIn:
                signInNotice(SettingsCopy.signInCommand(kind: kind, folderDisplay: provider.source.folderDisplay))
                    .padding(.leading, indent)
            default:
                EmptyView()
            }
        }
    }

    /// Ein Bedienelement je Zeile, immer an derselben Stelle (Entwurf E5).
    private func rowMenu(_ provider: any UsageProvider, kind: AccountDiscovery.FolderKind, name: String,
                         canRename: Bool, missing: Bool) -> some View {
        let items = AccountRowMenu.items(origin: provider.source.origin, manualPath: provider.source.folder?.path,
                                         canRename: canRename, missing: missing)
        return Menu {
            ForEach(items) { item in
                if item.dividerBefore { Divider() }
                Button(item.title, role: item.destructive ? .destructive : nil) {
                    switch item.action {
                    case .rename:
                        draft = store.customLabel(provider.id) ?? ""
                        editing = provider.id
                    case .reveal:
                        reveal(provider, kind: kind)
                    case .remove(let path):
                        removeFolder(path, kind: provider.kind)
                    }
                }
                .disabled(!item.enabled)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Aktionen")
        .accessibilityLabel("Aktionen für \(name)")
    }

    /// „E-Mail · Ordner“ in einer Zeile; passt der Ordner dort nicht ungekürzt, steht er auf
    /// einer eigenen Zeile. Erst wenn auch das nicht reicht, kürzt er in der Mitte. Der
    /// Tooltip nennt den vollen Pfad.
    private func detailLine(email: String?, provider: any UsageProvider, kind: AccountDiscovery.FolderKind) -> some View {
        let path = folderText(provider, kind: kind)
        return Group {
            if let email {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        Text(verbatim: email).fixedSize()
                        Text(verbatim: "·")
                        Text(verbatim: path).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: email).fixedSize(horizontal: false, vertical: true)
                        Text(verbatim: path).lineLimit(1).truncationMode(.middle)
                    }
                }
            } else {
                Text(verbatim: path).lineLimit(1).truncationMode(.middle)
            }
        }
        .hint()
        .textSelection(.enabled)
        .help(fullPath(provider, kind: kind).path)
    }

    /// „Keine Anmeldung in diesem Ordner.“ mit „Anmeldebefehl kopieren“; der Befehl steht im
    /// Tooltip des Knopfes und landet in der Zwischenablage (Entwurf E8).
    private func signInNotice(_ command: String) -> some View {
        let label = notice("exclamationmark.triangle", "Keine Anmeldung in diesem Ordner.", Severity.warn.textColor)
        let button = Button("Anmeldebefehl kopieren", systemImage: "doc.on.doc") { SettingsCopy.copy(command) }
            .buttonStyle(.link)
            .font(.system(size: 11))
            .help(command)
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { label.fixedSize(); button.fixedSize() }
            VStack(alignment: .leading, spacing: 2) { label; button }
        }
    }

    /// Feld mit Rand über die volle Zeilenbreite, „Fertig“ an der rechten Kante; Enter
    /// übernimmt, Esc bricht ab.
    private func editor(_ provider: any UsageProvider) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField("Bezeichnung", text: $draft, prompt: Text(provider.source.automaticLabel ?? "Bezeichnung"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: .infinity)
                    .onSubmit { commit(provider) }
                    .onExitCommand { editing = nil }
                    .onChange(of: draft) {
                        if draft.count > AccountSource.maxLabelLength { draft = String(draft.prefix(AccountSource.maxLabelLength)) }
                    }
                Button("Fertig") { commit(provider) }
            }
            Text(editorHint(provider))
                .hint()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func editorHint(_ provider: any UsageProvider) -> String {
        var hint = "Höchstens \(AccountSource.maxLabelLength) Zeichen."
        if let automatic = provider.source.automaticLabel, let source = provider.source.automaticLabelSource {
            hint = "Leer lassen für „\(automatic)“ (\(source)). " + hint
        }
        if draft.split(separator: " ").contains(where: { $0.count > 14 }) {
            hint += " Lange Wörter mit Leerzeichen oder Bindestrich trennen, dann bleibt die Bezeichnung im kleinen Widget lesbar."
        }
        return hint
    }

    private func commit(_ provider: any UsageProvider) {
        store.setLabel(provider.id, draft)
        editing = nil
    }

    /// Doppelter Ordner als Zeile wie die anderen: Ordner, rechts „Doppelt“ und das Menü,
    /// darunter, zu welchem Konto er gehört.
    func duplicateRow(_ entry: AccountEntry, kind: AccountDiscovery.FolderKind) -> some View {
        let provider = entry.provider
        let folder = folderText(provider, kind: kind)
        var owner = provider.displayName
        if case .duplicate(let id) = entry.status, let first = store.provider(id: id) {
            owner = store.label(for: first) ?? first.displayName
        }
        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .center, spacing: 8) {
                Label {
                    Text(verbatim: folder).lineLimit(1).truncationMode(.middle)
                } icon: {
                    Image(systemName: "info.circle").foregroundStyle(Color.primary.opacity(0.64))
                }
                .help(fullPath(provider, kind: kind).path)
                Spacer(minLength: 8)
                Text("Doppelt").hint().fixedSize()
                // Nur wirksame Punkte: „Im Finder zeigen“ (der Ordner ist da), „Entfernen“ nur bei
                // „Von Hand“; keine Bezeichnung, denn die Zeile zeigt kein eigenes Konto.
                rowMenu(provider, kind: kind, name: folder, canRename: false, missing: false)
            }
            Text("Selbes Konto wie „\(owner)“, wird nicht doppelt gezeigt.")
                .hint()
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 20)
        }
    }

    // MARK: Bausteine

    /// Hinweis in der Zeile: Symbol und Satz in `color`, ohne Hintergrundfläche (Entwurf E8).
    private func notice(_ symbol: String, _ text: String, _ color: Color) -> some View {
        Label {
            Text(text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: symbol)
        }
        .font(.system(size: 11))
        .foregroundStyle(color)
    }

    /// Voller Ordnerpfad, beim Standardkonto `~/.claude` bzw. `~/.codex` im Home.
    private func fullPath(_ provider: any UsageProvider, kind: AccountDiscovery.FolderKind) -> URL {
        provider.source.folder ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: kind.standardFolder)
    }

    /// Öffnet den Ordner im Finder (auch versteckte Ordner wie `~/.claude`).
    private func reveal(_ provider: any UsageProvider, kind: AccountDiscovery.FolderKind) {
        guard !store.isDemo else { return }
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: fullPath(provider, kind: kind).path)
    }

    /// Ordner wie angezeigt; beim Standardkonto `~/.claude` bzw. `~/.codex`.
    private func folderText(_ provider: any UsageProvider, kind: AccountDiscovery.FolderKind) -> String {
        provider.source.folderDisplay ?? "~/\(kind.standardFolder)"
    }

    private func visibility(_ provider: any UsageProvider) -> Binding<Bool> {
        Binding(
            get: { store.showsAsChecked(provider) },
            set: { show in
                store.setHidden(provider.id, !show)
                changed()
            }
        )
    }

    // MARK: Ordner

    private func addFolder(_ kind: AccountDiscovery.FolderKind) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.message = "Ordner, den \(kind.variable) für das weitere Konto nennt"
        panel.prompt = "Hinzufügen"
        guard panel.runModal() == .OK, let url = panel.url, !store.isDemo else { return }
        // Jeder Ordner erscheint danach als Zeile – auch doppelt oder ohne Anmeldung, mit Satz.
        var folders = settings.accountFolders[kind.rawValue] ?? []
        let path = url.standardizedFileURL.path
        if !folders.contains(where: { URL(filePath: $0).standardizedFileURL.path == path }) { folders.append(path) }
        settings.accountFolders[kind.rawValue] = folders
        changed()
    }

    private func removeFolder(_ path: String, kind: String) {
        guard !store.isDemo else { return }
        settings.accountFolders[kind]?.removeAll { URL(filePath: $0).standardizedFileURL.path == path }
        if settings.accountFolders[kind]?.isEmpty == true { settings.accountFolders[kind] = nil }
        changed()
    }
}

// MARK: - Bausteine der Einstellungen

extension View {
    /// Sekundärtext der Einstellungen: 11 pt, `.primary` mit 64 % Deckkraft – ≥ 4,5:1 Kontrast
    /// hell wie dunkel; das System-`.secondary` hat hell nur etwa 3,8:1 (Entwurf E10).
    func hint() -> some View {
        font(.system(size: 11)).foregroundStyle(Color.primary.opacity(0.64))
    }
}

/// ⓘ-Knopf mit Popover für Hintergrundtexte (Entwurf E1).
private struct HelpButton<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @State private var shown = false

    var body: some View {
        Button {
            shown.toggle()
        } label: {
            Image(systemName: "info.circle")
        }
        .buttonStyle(.borderless)
        .foregroundStyle(Color.primary.opacity(0.64))
        .help("Hilfe")
        .accessibilityLabel("Hilfe")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            content()
                .font(.callout)
                .frame(width: 300, alignment: .leading)
                .padding(12)
        }
    }
}

/// Beschriftung mit ⓘ dahinter.
private struct HelpLabel<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            HelpButton(content: content)
        }
    }
}

extension HelpLabel where Content == AnyView {
    init(_ title: String, help: String) {
        self.init(title) {
            AnyView(Text(help).fixedSize(horizontal: false, vertical: true))
        }
    }
}

/// Zeile mit Schalter rechts, Titel und ⓘ links, darunter eine optionale Sekundärzeile. Ist der
/// Schalter nicht verfügbar, werden nur Schalter und Titel grau; Sekundärzeile und ⓘ bleiben.
private struct SwitchRow: View {
    let title: String
    @Binding var isOn: Bool
    let enabled: Bool
    let detail: String?
    let help: String

    init(_ title: String, isOn: Binding<Bool>, enabled: Bool, detail: String?, help: String) {
        self.title = title
        _isOn = isOn
        self.enabled = enabled
        self.detail = detail
        self.help = help
    }

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(title)
                        .foregroundStyle(enabled ? Color.primary : Color(nsColor: .disabledControlTextColor))
                    HelpButton { Text(help).fixedSize(horizontal: false, vertical: true) }
                }
                if let detail {
                    Text(detail).hint().fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .disabled(!enabled)
        }
    }
}

// MARK: - Menü und Zwischenablage (testbar)

/// Einträge des ⋯-Menüs einer Kontozeile. Nur wirksame Punkte (Designer-Runde 1, PR #12):
/// „Bezeichnung ändern …“ nur bei eigenen Konten, „Entfernen“ nur bei Ordnern „von Hand“.
enum AccountRowMenu {
    enum Action: Equatable { case rename, reveal, remove(String) }

    struct Item: Identifiable, Equatable {
        let title: String
        let action: Action
        var enabled = true
        var destructive = false
        var dividerBefore = false
        var id: String { title }
    }

    static func items(origin: AccountSource.Origin, manualPath: String?, canRename: Bool, missing: Bool) -> [Item] {
        var items: [Item] = []
        if canRename { items.append(Item(title: "Bezeichnung ändern …", action: .rename)) }
        items.append(Item(title: "Im Finder zeigen", action: .reveal, enabled: !missing))
        if origin == .manual, let manualPath {
            items.append(Item(title: "Entfernen", action: .remove(manualPath), destructive: true, dividerBefore: true))
        }
        return items
    }
}

/// „Anmeldebefehl kopieren“ und „Befehl kopieren“.
enum SettingsCopy {
    /// Befehl für den Ordner der Zeile, wie er angezeigt wird (`~/claude-alt`); beim
    /// Standardkonto `~/.claude` bzw. `~/.codex`.
    static func signInCommand(kind: AccountDiscovery.FolderKind, folderDisplay: String?) -> String {
        kind.signInCommand(folder: folderDisplay ?? "~/\(kind.standardFolder)")
    }

    static func copy(_ text: String, to pasteboard: NSPasteboard = .general) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// Texte der ⓘ-Popover, wörtlich aus den früheren Fußnoten.
enum SettingsHelp {
    static let billingDay = "Beginn des Zeitraums „Abrechnungsmonat“. In kürzeren Monaten gilt der Monatsletzte."
    static let interval = "Die Usage-Endpunkte sind hart rate-limitiert. Kürzer als 5 Minuten führt zu Fehlern."
    static let cloud = "Limits und Verbrauch dieses Macs – Prozente, Reset-Zeiten, Tagessummen – in deine private iCloud-Datenbank, für die Token-Stats-App auf dem iPhone. Keine Zugangsdaten, keine Logs."
    static let updates = "Einmal täglich, ohne Systemdaten. Updates werden beim Beenden installiert."
}

#if DEBUG
// MARK: - Bilder der Einstellungen ohne Bildschirm

/// `TOKENSTATS_SETTINGS_SHOTS=<Ordner>` (nur Debug, mit `TOKENSTATS_DEMO_ACCOUNTS`): rendert
/// die Einstellungen offscreen in voller Höhe, dazu Popover- und Menüinhalte neben ihrer Zeile.
/// Für Reviews bei gesperrtem Bildschirm; Schalter zeichnet AppKit offscreen als inaktiv.
@MainActor
struct SettingsScreenshots {
    let settings: AppSettings
    let store: UsageStore
    let consumption: ConsumptionStore
    let updater: Updater

    func run(into directory: URL) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let scenario = ProcessInfo.processInfo.environment["TOKENSTATS_DEMO_ACCOUNTS"] ?? "demo"
            for (suffix, appearance) in [("hell", NSAppearance.Name.aqua), ("dunkel", .darkAqua)] {
                func file(_ name: String) -> URL { directory.appending(path: "\(name)-\(suffix).png") }
                SettingsView.heightLimit = 10_000
                try render(SettingsView(settings: settings, store: store, consumption: consumption, updater: updater),
                           appearance, to: file("einstellungen-voll-\(scenario)"))
                let sections = AccountsSections(settings: settings, store: store) {}
                let claude = sections.entries(.claude)
                if let edit = ProcessInfo.processInfo.environment["TOKENSTATS_DEMO_EDIT"], !edit.isEmpty {
                    let editing = AccountsSections(settings: settings, store: store, editing: edit,
                                                   draft: store.customLabel(edit) ?? "") {}
                    try render(form { editing.kindSection(.claude, claude) }, appearance, to: file("bezeichnung-bearbeiten"))
                }
                guard scenario == "invalid" else { continue }
                unsetenv("TOKENSTATS_DEMO_EDIT")
                try render(attached(form {
                    Section("Daten") {
                        LabeledContent { Text("1.") } label: { HelpLabel("Stichtag des Abos", help: SettingsHelp.billingDay) }
                    }
                }, leading: 150, popover: true) { Text(SettingsHelp.billingDay).fixedSize(horizontal: false, vertical: true) },
                    appearance, to: file("popover-stichtag"))
                try render(attached(form {
                    Section("iPhone") {
                        SwitchRow("Stand nach iCloud übertragen", isOn: .constant(true), enabled: true,
                                  detail: "Für die Token-Stats-App auf dem iPhone", help: SettingsHelp.cloud)
                    }
                }, leading: 110, popover: true) { Text(SettingsHelp.cloud).fixedSize(horizontal: false, vertical: true) },
                    appearance, to: file("popover-icloud"))
                try render(attached(form {
                    Section("Claude-Konten") {
                        LabeledContent { Button("Ordner hinzufügen …") {} } label: { HelpLabel("Weiteres Konto") { EmptyView() } }
                    }
                }, leading: 30, popover: true) { sections.addHelp(.claude) }, appearance, to: file("popover-weiteres-konto"))
                // Menüs: dieselben Einträge wie das echte ⋯-Menü (`AccountRowMenu`).
                if let normal = claude.first(where: { !$0.isDuplicate && $0.provider.source.origin == .manual && $0.status != .missingFolder }) ?? claude.first {
                    try render(attached(form { Section("Claude-Konten") { sections.accountRow(normal, kind: .claude) } }, leading: 250) {
                        menuCard(AccountRowMenu.items(origin: normal.provider.source.origin, manualPath: normal.provider.source.folder?.path,
                                                      canRename: true, missing: false))
                    }, appearance, to: file("menue-konto"))
                }
                if let duplicate = claude.first(where: \.isDuplicate) {
                    try render(attached(form { Section("Claude-Konten") { sections.duplicateRow(duplicate, kind: .claude) } }, leading: 250) {
                        menuCard(AccountRowMenu.items(origin: duplicate.provider.source.origin, manualPath: duplicate.provider.source.folder?.path,
                                                      canRename: false, missing: false))
                    }, appearance, to: file("menue-doppelt"))
                }
            }
            NSApp.terminate(nil)
        } catch {
            FileHandle.standardError.write(Data("Bilder fehlgeschlagen: \(error)\n".utf8))
            exit(1)
        }
    }

    private func form(@ViewBuilder _ content: () -> some View) -> some View {
        Form { content() }.formStyle(.grouped).frame(width: 460).fixedSize(horizontal: false, vertical: true)
    }

    /// Zeile mit schwebender Fläche darunter (Popover bzw. Menü), versetzt um `leading`.
    private func attached(_ row: some View, leading: CGFloat, popover: Bool = false,
                          @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: -14) {
            row
            Group {
                if popover {
                    // Wie im echten Popover (HelpButton): callout, 300 pt breit, 12 pt Rand.
                    floating(content().font(.callout).frame(width: 300, alignment: .leading).padding(12))
                } else {
                    content()
                }
            }
            .padding(.leading, leading)
                .padding(.bottom, 24)
        }
        .frame(width: 460, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func floating(_ content: some View) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.15)))
            .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
    }

    private func menuCard(_ items: [AccountRowMenu.Item]) -> some View {
        floating(
            VStack(alignment: .leading, spacing: 0) {
                ForEach(items) { item in
                    if item.dividerBefore { Divider().padding(.vertical, 5).padding(.horizontal, 10) }
                    Text(item.title)
                        .foregroundStyle(item.enabled ? Color.primary : Color(nsColor: .disabledControlTextColor))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 3)
                }
            }
            .font(.system(size: 13))
            .padding(.vertical, 5)
            .frame(minWidth: 180, alignment: .leading)
        )
        .fixedSize()
    }

    private func render(_ view: some View, _ appearance: NSAppearance.Name, to url: URL) throws {
        let hosting = NSHostingView(rootView: view.environment(\.colorScheme, appearance == .darkAqua ? .dark : .light))
        hosting.appearance = NSAppearance(named: appearance)
        let window = NSWindow(contentRect: CGRect(x: -20_000, y: -20_000, width: 460, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.4)
        let size = hosting.fittingSize
        window.setContentSize(size)
        hosting.frame = CGRect(origin: .zero, size: size)
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.4)
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { throw CocoaError(.fileWriteUnknown) }
        NSAppearance(named: appearance)!.performAsCurrentDrawingAppearance {
            hosting.cacheDisplay(in: hosting.bounds, to: rep)
        }
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
        print(url.path)
    }
}
#endif
