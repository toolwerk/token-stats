import SwiftUI

// Kopf aus PR #5 („Mehrere Konten“). Seit dem Zusammenführen mit „Widgets einheitlich“ (#4)
// zeichnen die Widgets ihren Kopf mit den Stufen S1–S8 aus WidgetBlocks.swift (HeaderLine,
// HeaderTwoLines, HeaderWrapped). Die reinen Umbruch-Helfer hier sind weiter getestet
// (LimitsAccountsTests); die View selbst wird nicht mehr verwendet.

/// Kopfzeile der Widgets: Roboter · Titel · rechts der Zustandspunkt des knappsten Limits.
///
/// Nichts wird gekürzt (SPEC §6). Passt nicht alles in eine Zeile, nimmt der Kopf die erste
/// passende Form: Details unter dem Titel; Titel am „·“ geteilt („Claude“ / „· Kunde A“);
/// Kontoname zweizeilig mit „Claude · Tarif“ darunter; erst zuletzt freier Umbruch. So hat ein
/// Kontoname bis 24 Zeichen höchstens zwei Titelzeilen. Die Stufen S1–S8 aus „Widgets
/// einheitlich“ (#4) ersetzen das später.
struct WidgetHeader: View {
    let title: String
    let detail: String?
    let severity: Severity?
    /// Pflichtdetail, das nie wegfällt und eine eigene Zeile über dem Tarif bekommt:
    /// „knappstes Konto“, wenn das gezeigte Konto von selbst wechselt.
    var selection: String? = nil

    private static let titleFont = Font.system(size: 12, weight: .bold)
    private static let detailFont = Font.system(size: 10.5)

    var body: some View {
        let parts = title.components(separatedBy: " · ")
        let kind = parts.count > 1 ? parts[0] : nil
        let account = parts.count > 1 ? parts.dropFirst().joined(separator: " · ") : nil
        let splits = account.map(Self.twoLineSplits) ?? []
        ViewThatFits(in: .horizontal) {
            // Eine Zeile.
            row(alignment: .center, dot: true) {
                HStack(spacing: 6) {
                    line(title, Self.titleFont)
                    if let inline = [selection, detail].compactMap({ $0 }).joined(separator: " · ").nilIfEmpty {
                        line(inline, Self.detailFont).foregroundStyle(.secondary)
                    }
                }
            }
            // Titel in einer Zeile, Details darunter. Beim knappsten Konto nicht: Dort steht in
            // jeder Stufe zuerst der Kontoname, dann „knappstes Konto“, dann „Claude · Tarif“.
            // Jede Form gibt es mit den Details in einer Zeile, mit „+N Limits“ in eigener Zeile
            // und mit jedem Detail in eigener Zeile (`detailVariants`).
            if selection == nil {
                ForEach(0..<Self.detailVariantCount, id: \.self) { variant in
                    row(dot: false) {
                        stack([line(title, Self.titleFont)], details: Self.detailVariant([selection, detail], variant),
                              dot: false, dotOnTitle: true)
                    }
                }
            }
            // Erst mit Punkt rechts im Kopf, dann mit Punkt in der Detailzeile (Titel 12 pt breiter).
            // Kandidaten: Titel am „·“ („Claude“ / „· Kunde A“), dann der Kontoname zweizeilig an
            // Leerzeichen oder Bindestrich mit „Claude · Tarif“ darunter.
            if let kind, let account {
                ForEach(Self.candidates(splits: splits.count, accountFirst: selection != nil), id: \.self) { candidate in
                    let dotInRow = candidate.dotInRow
                    // Der Punkt steht in der ersten Titelzeile, nicht neben dem ganzen Block: So
                    // begrenzt er nur die Titelzeile, und die Details dürfen die volle Breite nutzen.
                    row(dot: false) {
                        let kindDetails = Self.detailVariant([selection, [kind, detail].compactMap { $0 }.joined(separator: " · ")],
                                                             candidate.details)
                        if candidate.accountLine {
                            stack([line(account, Self.titleFont)], details: kindDetails, dot: !dotInRow, dotOnTitle: dotInRow)
                        } else if let index = candidate.split {
                            stack([line(splits[index][0], Self.titleFont), line(splits[index][1], Self.titleFont)],
                                  details: kindDetails, dot: !dotInRow, dotOnTitle: dotInRow)
                        } else {
                            // Der Trennpunkt beginnt die zweite Zeile („Claude“ / „· Kunde A“), statt
                            // am Zeilenende zu hängen (Designer-Prüfung PR #5, Runde 5).
                            stack([line(kind, Self.titleFont), line("· " + account, .system(size: 12))],
                                  details: Self.detailVariant([selection, detail], candidate.details),
                                  dot: !dotInRow, dotOnTitle: dotInRow)
                        }
                    }
                }
            }
            // Letzter Ausweg: Titel bricht nur an Leerzeichen und Bindestrichen um, die Details an
            // „ · “ und Leerzeichen; nie mitten im Wort und nie breiter als die Kachel – sonst
            // drückt eine zu lange Detailzeile („Max 20× · +2 Limits“) den Inhalt an den rechten
            // Rand (Designer-Prüfung PR #5, Runde 3).
            // Wie Stufe S6–S8 des Entwurfs: im letzten Ausweg ist der Kontoname der Titel, „Claude · Tarif“
            // steht in der Detailzeile – das spart eine Titelzeile (z. B. „MÖBELWERKSTATT“).
            let accountFirst = kind != nil && account != nil
            // Der Punkt steht hier rechts in der ersten Detailzeile (wie Stufe S7), damit der
            // Titel die volle Breite hat – sonst ragte „· kundenbetreuung-“ in den Innenrand.
            row(dot: false) {
                VStack(alignment: .leading, spacing: 1) {
                    // Gemessener Umbruch: Trennpunkt vorn, wenn „· Name“ passt, sonst am Zeilenende;
                    // zu breite Einzelwörter („MÖBELWERKSTATT“) brechen zuletzt zeichenweise.
                    WrappedTitle(accountFirst ? account! : title, size: 12)
                    let details = (accountFirst ? [selection, [kind!, detail].compactMap { $0 }.joined(separator: " · ")] : [selection, detail])
                        .compactMap { $0?.nilIfEmpty }
                    ForEach(details.indices, id: \.self) { index in
                        // spacing 0: Der Abstand zum Punkt kommt nur vom Spacer (Entwurf §3: sonst
                        // werden aus 6 pt 12 pt und „Claude · Max 5×“ bricht um).
                        HStack(alignment: .top, spacing: 0) {
                            TokenFlow(spacing: Self.detailSpace) {
                                ForEach(Array(Self.detailTokens(details[index]).enumerated()), id: \.offset) { _, token in
                                    Text(token).font(Self.detailFont).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                                }
                            }
                            // Erst die Details, dann der Abstand zum Punkt – sonst teilt der HStack
                            // die Breite auf, und „Claude · Max 5×“ bricht unnötig um.
                            .layoutPriority(1)
                            if index == 0, severity != nil {
                                Spacer(minLength: 6)
                                circle.padding(.top, 3)
                            }
                        }
                    }
                    if details.isEmpty, severity != nil {
                        HStack(spacing: 0) { Spacer(minLength: 6); circle }
                    }
                }
            }
        }
    }

    /// Stellen, an denen eine Detailzeile umbrechen darf: nach „ · “, sonst nach Leerzeichen,
    /// wobei „+2 Limits“ und „Max 20×“ zusammenbleiben.
    nonisolated static func detailTokens(_ text: String) -> [String] {
        // Der Trennpunkt beginnt den nächsten Teil („Max 20×“ / „· +2 Limits“), wie im Titel.
        // Kein Leerzeichen am Ende: Den Abstand setzt `TokenFlow` (`detailSpace`), und am
        // Zeilenende zählt er nicht mit.
        let parts = text.components(separatedBy: " · ")
        return parts.enumerated().map { index, part in (index == 0 ? "" : "· ") + part }
    }

    /// Breite eines Leerzeichens in der Detailschrift – Abstand zwischen zwei Detail-Teilen.
    nonisolated static let detailSpace: CGFloat = TextWidth.measure([(" ", .regular)], size: 10.5)

    private func row(alignment: VerticalAlignment = .top, dot: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        // Abstände ausdrücklich, ohne Stack-Spacing obendrauf (Entwurf §3): Icon → Titel 6,
        // Inhalt → Punkt mindestens 6.
        HStack(alignment: alignment, spacing: 0) {
            RobotIcon(size: 13)
            content().padding(.leading, 6)
            if dot {
                Spacer(minLength: 6)
                circle.padding(.top, alignment == .top ? 4 : 0)
            }
        }
    }

    @ViewBuilder private var circle: some View {
        if let severity {
            Circle().fill(severity.color).frame(width: 7, height: 7)
        }
    }

    private func stack(_ titleLines: [AnyView], details: [String?], dot: Bool, dotOnTitle: Bool = false) -> some View {
        // Kein Zusatzabstand zwischen den Kopfzeilen: Der Zeilenabstand der Schrift reicht, und
        // in der kleinsten Kachel zählt jeder Punkt (Entwurf „Widgets einheitlich“ §4.1).
        VStack(alignment: .leading, spacing: 0) {
            ForEach(titleLines.indices, id: \.self) { index in
                if index == 0, dotOnTitle, severity != nil {
                    HStack(spacing: 0) {
                        titleLines[index]
                        Spacer(minLength: 6)
                        circle
                    }
                } else {
                    titleLines[index]
                }
            }
            stackDetails(details, dot: dot)
        }
    }

    /// Detailzeilen; mit `dot` steht der Zustandspunkt rechts in der ersten (Stufe S7).
    @ViewBuilder
    private func stackDetails(_ details: [String?], dot: Bool) -> some View {
        let lines = details.compactMap { $0?.nilIfEmpty }
        ForEach(lines.indices, id: \.self) { index in
            HStack(spacing: 0) {
                // Einzeilige Detailzeile in fester Höhe 12 pt (Entwurf §4.1); die Glyphen passen.
                line(lines[index], Self.detailFont).foregroundStyle(.secondary).frame(height: 12)
                if dot, index == 0, severity != nil {
                    Spacer(minLength: 6)
                    circle
                }
            }
        }
        if dot, lines.isEmpty, severity != nil {
            HStack(spacing: 0) { Spacer(minLength: 6); circle }
        }
    }

    /// Eine Zeile, die nie umbricht – passt sie nicht, scheitert die Form (`ViewThatFits`).
    private func line(_ text: String, _ font: Font) -> AnyView {
        AnyView(Text(text).font(font).lineLimit(1).fixedSize())
    }

    /// Eine Form des zweizeiligen Titels; `split == nil` = Teilung am „·“.
    struct Candidate: Hashable {
        var dotInRow: Bool
        var split: Int?
        /// Kontoname einzeilig als Titel, „Claude · Tarif“ darunter.
        var accountLine = false
        /// Welche Variante der Detailzeilen (`detailVariant`).
        var details = 0
    }

    /// `accountFirst` beim knappsten Konto: statt der Teilung am „·“ der Kontoname als Titel.
    /// Je Titelform zuerst die Details in einer Zeile, dann aufgeteilt.
    static func candidates(splits: Int, accountFirst: Bool = false) -> [Candidate] {
        [true, false].flatMap { dot in
            ([Candidate(dotInRow: dot, split: nil, accountLine: accountFirst)]
                + (0..<splits).map { Candidate(dotInRow: dot, split: $0) })
                .flatMap { form in (0..<detailVariantCount).map { var c = form; c.details = $0; return c } }
        }
    }

    static let detailVariantCount = 3

    /// Detailzeilen in drei Stufen: wie gegeben; der letzte Teil der letzten Zeile („+2 Limits“)
    /// in eigener Zeile; jeder Teil in eigener Zeile. Nie ein Bruch mitten in einem Teil.
    nonisolated static func detailVariant(_ details: [String?], _ variant: Int) -> [String?] {
        let lines = details.compactMap { $0?.nilIfEmpty }
        switch variant {
        case 0:
            return lines
        case 1:
            guard let last = lines.last, let range = last.range(of: " · ", options: .backwards) else { return lines }
            // Der Trennpunkt beginnt die neue Zeile, wie überall („Max 20×“ / „· +1 Limit“).
            return lines.dropLast() + [String(last[..<range.lowerBound]), "· " + String(last[range.upperBound...])]
        default:
            return lines.flatMap { line in
                line.components(separatedBy: " · ").enumerated().map { $0.offset == 0 ? $0.element : "· " + $0.element }
            }
        }
    }

    /// Stellen, an denen ein Name umbrechen darf: nach einem Leerzeichen oder Bindestrich.
    /// „Kunde Schmidt Beratung“ → „Kunde “, „Schmidt “, „Beratung“.
    nonisolated static func breakTokens(_ text: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if character == " " || character == "-" {
                tokens.append(current)
                current = ""
            }
        }
        if !current.isEmpty { tokens.append(current) }
        // Der Trennpunkt gehört zum folgenden Teil („· Kunde “) – für die zweizeiligen Teilungen.
        // Den freien Umbruch mit Messung übernimmt `TitleWrap`.
        var merged: [String] = []
        var pending = ""
        for token in tokens {
            if token == "· " { pending += token; continue }
            merged.append(pending + token)
            pending = ""
        }
        if !pending.isEmpty { merged.append(pending) }
        return merged
    }

    /// Alle Teilungen in zwei Zeilen an erlaubten Stellen, die längere erste Zeile zuerst.
    nonisolated static func twoLineSplits(_ text: String) -> [[String]] {
        let tokens = breakTokens(text)
        guard tokens.count > 1 else { return [] }
        return (1..<tokens.count).reversed().map { split in
            [tokens[..<split].joined().trimmingCharacters(in: .whitespaces),
             tokens[split...].joined().trimmingCharacters(in: .whitespaces)]
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

