import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami
import "../code/util.js" as U

ColumnLayout {
    id: view
    property var info: null
    property var updated: null
    property bool expanded: false
    signal refreshRequested()
    signal toggleTrayRequested(string key)

    property string page: "limits"
    property int rangeDays: 7
    property int now: 0   // bumped by a timer so "resets in" and pace texts stay current
    // gewählter Anbieter (kind) und gewähltes Konto (ID); leer oder verschwunden = jeweils das knappste.
    // „Verbrauch“ gilt je Anbieter, die Protokolle nennen kein Konto.
    property string currentKind: ""
    property string currentId: ""
    property var chosenByKind: ({})
    // Stabile Liste der Anbieter-Kennungen: ändert sich nur, wenn ein Anbieter hinzu- oder wegfällt,
    // damit TabBar die TabButtons bei Daten-Updates (z. B. Toggle) nicht neu erzeugt und der Balken nicht springt.
    property var providerKinds: []
    readonly property var providers: info && info.providers ? info.providers : []
    onProvidersChanged: {
        var kinds = providers.map(function (p) { return p.kind })
        if (kinds.length !== providerKinds.length || kinds.some(function (k, i) { return k !== providerKinds[i] }))
            providerKinds = kinds
    }
    readonly property var provider: providerByKind(currentKind)
                                    || providerByKind(info && info.tightestProvider ? info.tightestProvider : "")
                                    || (providers.length ? providers[0] : null)
    readonly property int providerIndex: provider ? providerKinds.indexOf(provider.kind) : -1
    readonly property var accounts: provider && provider.accounts ? provider.accounts : []
    readonly property var tightestAcc: accountById(provider && provider.tightest ? provider.tightest : "") || (accounts.length ? accounts[0] : null)
    readonly property var acc: accountById(currentId) || tightestAcc
    // Konten, deren Protokolle zählen (ohne fehlende Ordner)
    readonly property int usageAccounts: provider && provider.usageAccounts !== undefined ? provider.usageAccounts : accounts.length

    // beim Öffnen sind knappster Anbieter und dessen knappstes Konto gewählt
    onExpandedChanged: if (expanded) {
        currentKind = info && info.tightestProvider ? info.tightestProvider : ""
        currentId = ""
    }

    spacing: 0
    Layout.preferredWidth: Kirigami.Units.gridUnit * 24
    Layout.preferredHeight: Kirigami.Units.gridUnit * 34

    // Textfarben je Zustand (Sätze, Prozente, Pace-Text, Abzeichen, graue Fehler-Chips) mit mindestens 4,5:1.
    // Die Breeze-Farben (Kirigami positive/neutral/negative/disabled) bleiben für Balken und Punkte: Auf Breeze
    // hell (#eff0f1) haben sie als Text nur 2,5:1 (grün, orange), 3,7:1 (rot) und 2,3:1 (grau). Ein Ton für hell
    // und dunkel zugleich geht nicht, darum je nach Helligkeit des Grunds (Rechnung im PR #5, Runde 14):
    // hell auf #eff0f1: grün #277a4d 4,6:1, orange #744f00 6,4:1, rot #952f1a 6,8:1, grau #5f6265 5,4:1;
    // dunkel auf #202326: grün #4cbe83 6,8:1, orange #e8b24a 8,2:1, rot #f59a8a 7,4:1, grau #a3a7ab 6,5:1.
    readonly property bool darkTheme: Kirigami.ColorUtils.brightnessForColor(Kirigami.Theme.backgroundColor) === Kirigami.ColorUtils.Dark
    readonly property color errorTextColor: darkTheme ? "#f59a8a" : "#952f1a"
    readonly property color problemTextColor: darkTheme ? "#a3a7ab" : "#5f6265"
    function textTint(pct) {
        return pct >= 100 ? errorTextColor
             : pct >= 80 ? (darkTheme ? "#e8b24a" : "#744f00") : (darkTheme ? "#4cbe83" : "#277a4d")
    }

    function tint(pct) {
        return pct >= 100 ? Kirigami.Theme.negativeTextColor
             : pct >= 80 ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.positiveTextColor
    }
    function providerByKind(kind) {
        for (var i = 0; i < providers.length; i++)
            if (providers[i].kind === kind) return providers[i]
        return null
    }
    function accountById(id) {
        for (var i = 0; i < accounts.length; i++)
            if (accounts[i].id === id) return accounts[i]
        return null
    }
    function selectProvider(kind) {
        currentKind = kind
        currentId = chosenByKind[kind] || ""
    }
    function selectAccount(id) {
        currentId = id
        if (provider) {
            var next = Object.assign({}, chosenByKind)
            next[provider.kind] = id
            chosenByKind = next
        }
    }
    // Zustandspunkt: Farbe des knappsten Limits, grau ohne Stand und bei Fehlerkonten
    function dotColor(a) {
        return !a || a.problem || a.pct === null || a.pct === undefined ? Kirigami.Theme.disabledTextColor : tint(a.pct)
    }

    // header: title and page switch
    RowLayout {
        Layout.fillWidth: true
        Layout.margins: Kirigami.Units.largeSpacing
        Kirigami.Heading { text: "Token Stats"; level: 2; font.bold: true; Layout.fillWidth: true }
        RowLayout {
            spacing: 0
            PC3.Button { text: "Limits"; checkable: true; checked: view.page === "limits"; autoExclusive: true; onClicked: view.page = "limits" }
            PC3.Button { text: "Verbrauch"; checkable: true; checked: view.page === "usage"; autoExclusive: true; onClicked: view.page = "usage" }
        }
    }
    // Anbieter-Leiste: ein Tab je erkanntem Anbieter auf beiden Seiten, der Punkt zeigt das knappste Konto
    PC3.TabBar {
        visible: view.providerKinds.length > 0
        currentIndex: view.providerIndex
        Layout.fillWidth: true
        Repeater {
            model: view.providerKinds
            PC3.TabButton {
                id: ptab
                required property string modelData
                readonly property var prov: view.providerByKind(modelData)
                text: prov ? prov.name : modelData
                checked: view.provider !== null && view.provider.kind === modelData
                onClicked: view.selectProvider(modelData)
                contentItem: RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Item { Layout.fillWidth: true }
                    PC3.Label { text: "●"; color: view.dotColor(ptab.prov) }
                    PC3.Label { text: ptab.prov ? ptab.prov.name : ptab.modelData }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }
    // Kontoleiste: nur auf „Limits“ und ab zwei Konten; bricht um, nichts wird gekürzt
    Flow {
        id: accountBar
        visible: view.page === "limits" && view.accounts.length > 1
        Layout.fillWidth: true
        Layout.leftMargin: Kirigami.Units.largeSpacing
        Layout.rightMargin: Kirigami.Units.largeSpacing
        Layout.topMargin: Kirigami.Units.smallSpacing
        Layout.bottomMargin: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.smallSpacing
        Repeater {
            model: view.accounts
            QQC2.AbstractButton {
                id: chip
                required property var modelData
                readonly property bool selected: view.acc !== null && view.acc.id === modelData.id
                readonly property color fg: modelData.problem ? view.problemTextColor : Kirigami.Theme.textColor
                // „!“ nur als Zeichen; für Screenreader steht der Zustand in der Beschreibung
                text: modelData.label
                Accessible.description: modelData.problem ? "Fehler" : ""
                hoverEnabled: true
                // AbstractButton ist die Vorlage ohne eigene Größe; wie bei QQC2.Button aus Inhalt und Rand
                implicitWidth: Math.max(implicitBackgroundWidth + leftInset + rightInset,
                                        implicitContentWidth + leftPadding + rightPadding)
                implicitHeight: Math.max(implicitBackgroundHeight + topInset + bottomInset,
                                         implicitContentHeight + topPadding + bottomPadding)
                width: Math.min(implicitWidth, accountBar.width)
                topPadding: Kirigami.Units.smallSpacing
                bottomPadding: Kirigami.Units.smallSpacing
                leftPadding: Kirigami.Units.largeSpacing
                rightPadding: Kirigami.Units.largeSpacing
                onClicked: view.selectAccount(modelData.id)
                background: Rectangle {
                    radius: Kirigami.Units.smallSpacing * 2
                    readonly property color hl: Kirigami.Theme.highlightColor
                    readonly property color tc: Kirigami.Theme.textColor
                    color: chip.selected ? Qt.rgba(hl.r, hl.g, hl.b, 0.2)
                         : chip.hovered ? Qt.rgba(tc.r, tc.g, tc.b, 0.08) : "transparent"
                    border.width: 1
                    border.color: chip.selected ? hl : Qt.rgba(tc.r, tc.g, tc.b, 0.25)
                }
                contentItem: RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    PC3.Label { text: "●"; color: view.dotColor(chip.modelData); Layout.alignment: Qt.AlignTop }
                    PC3.Label {
                        text: chip.modelData.label
                        color: chip.fg
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                        // Platz für Punkt und „!“ freihalten, der Rest bricht um
                        Layout.maximumWidth: Math.max(Kirigami.Units.gridUnit * 2,
                                                      accountBar.width - chip.leftPadding - chip.rightPadding - Kirigami.Units.gridUnit * 2)
                    }
                    PC3.Label {
                        visible: chip.modelData.problem
                        text: "!"
                        font.bold: true
                        color: chip.fg
                        Layout.alignment: Qt.AlignTop
                    }
                }
            }
        }
    }
    Kirigami.Separator { Layout.fillWidth: true }

    PC3.ScrollView {
        Layout.fillWidth: true
        Layout.fillHeight: true
        contentWidth: availableWidth
        // nur senkrecht blättern: Inhalt bricht auf die Breite um, waagerecht gibt es nichts zu sehen
        QQC2.ScrollBar.horizontal.policy: QQC2.ScrollBar.AlwaysOff
        ColumnLayout {
            width: parent.width
            spacing: Kirigami.Units.largeSpacing
            Loader {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing
                sourceComponent: !view.info ? loading
                               : view.providers.length === 0 ? emptyPage
                               : view.page !== "limits" ? (view.provider && !view.provider.hasUsage ? noUsagePage : usagePage)
                               : !view.acc ? emptyPage
                               : view.acc.state === "missingFolder" ? missingPage : limitsPage
            }
        }
    }

    // footer
    Kirigami.Separator { Layout.fillWidth: true }
    RowLayout {
        Layout.fillWidth: true
        Layout.margins: Kirigami.Units.largeSpacing
        // Stand und Hinweis; ein Befehl im Hinweis steht auf eigener Zeile (PartsText)
        PartsText {
            Layout.fillWidth: true
            opacity: 0.7
            parts: {
                var stand = view.updated ? "Stand " + Qt.formatTime(view.updated, "hh:mm") : "lädt …"
                // ohne Stand steht der Hinweis schon im Inhalt (limitsPage), unten nicht noch einmal
                var withValues = view.acc && view.acc.limits && view.acc.limits.length > 0
                var usageErr = view.provider && view.provider.usageError ? view.provider.usageError
                             : (view.info && view.info.error ? view.info.error : null)
                var warning = view.page === "limits" ? (withValues && view.acc.errorParts ? view.acc.errorParts : [])
                            : (usageErr ? [{ kind: "text", text: usageErr }] : [])
                if (!warning.length) return [{ kind: "text", text: stand }]
                var prefix = stand + "  ·  ⚠"
                if (warning[0].kind === "text") {
                    var first = { kind: "text", text: prefix + " " + warning[0].text }
                    if (warning[0].segments)
                        first.segments = [{ text: prefix, mono: false }].concat(warning[0].segments)
                    return [first].concat(warning.slice(1))
                }
                return [{ kind: "text", text: prefix }].concat(warning)
            }
        }
        PC3.ToolButton { icon.name: "view-refresh"; onClicked: view.refreshRequested() }
    }

    Component { id: loading; PC3.Label { text: "Lädt …"; opacity: 0.7 } }

    Component {
        id: emptyPage
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Heading {
                text: "Kein Claude-Konto gefunden"
                level: 3
                font.bold: true
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
            PartsText {
                parts: view.info.emptyParts || []
                Layout.fillWidth: true
                opacity: 0.7
            }
        }
    }

    // Konto aus TOKENSTATS_CLAUDE_DIRS oder CLAUDE_CONFIG_DIR, dessen Ordner fehlt: wird nicht abgefragt
    Component {
        id: missingPage
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Heading {
                text: view.acc.title
                level: 3
                font.bold: true
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                elide: Text.ElideNone
            }
            PC3.Label {
                text: view.acc.missing || ""
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                color: view.errorTextColor
            }
            PC3.Label {
                text: view.acc.missingHint || ""
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.7
            }
        }
    }

    Component {
        id: limitsPage
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing * 1.5
            readonly property var activeLimits: view.acc.limits.filter(function (l) { return l.inTray !== false })
            readonly property var badgeLimits: activeLimits.length > 0 ? activeLimits : view.acc.limits
            readonly property real worst: Math.max(0, Math.max.apply(null, badgeLimits.map(function (l) { return l.pct })))
            RowLayout {
                Layout.fillWidth: true
                // darf zweizeilig werden: bekommt zuerst seine volle Breite und bricht erst um, wenn die Zeile nicht reicht
                Kirigami.Heading {
                    text: view.acc.title
                    level: 3
                    font.bold: true
                    Layout.preferredWidth: implicitWidth
                    Layout.maximumWidth: implicitWidth
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                PC3.Label {
                    text: view.acc.plan
                    opacity: 0.7
                    font.family: "monospace"
                    Layout.fillWidth: true
                    Layout.minimumWidth: 0
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                }
                PC3.Label {
                    // ohne Stand (Fehlerkonto) kein Abzeichen – sonst stünde dort ein grünes „0 %“
                    visible: view.acc.limits.length > 0
                    text: Math.round(worst) + " %"
                    font.bold: true
                    color: view.textTint(worst)
                    leftPadding: 10; rightPadding: 10
                    background: Rectangle { radius: height / 2; color: "transparent"; border.width: 1; border.color: view.tint(worst) }
                }
            }
            PartsText {
                visible: view.acc.limits.length === 0
                Layout.fillWidth: true
                opacity: 0.7
                parts: view.acc.errorParts && view.acc.errorParts.length ? view.acc.errorParts
                     : [{ kind: "text", text: "Noch kein Stand – fragt beim nächsten Takt ab." }]
            }
            Repeater {
                model: view.acc.limits
                ColumnLayout {
                    id: row
                    required property var modelData
                    readonly property var st: { view.now; return U.limitState(modelData) }
                    readonly property bool muted: modelData.inTray === false
                    Layout.fillWidth: true
                    spacing: 4
                    opacity: muted ? 0.55 : 1.0
                    RowLayout {
                        Layout.fillWidth: true
                        Kirigami.Heading { text: row.modelData.title; level: 4 }
                        PC3.Label { text: row.modelData.sub; opacity: 0.7 }
                        Item { Layout.fillWidth: true }
                        PC3.ToolButton {
                            visible: !!row.modelData.key
                            icon.name: row.muted ? "view-hidden" : "view-visible"
                            flat: true
                            display: QQC2.AbstractButton.IconOnly
                            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium + 8
                            Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium + 8
                            opacity: row.muted ? 0.9 : 0.65
                            PC3.ToolTip.visible: hovered
                            PC3.ToolTip.text: row.muted
                                ? "Für Taskbar ignoriert – klicken zum Aktivieren"
                                : "Zählt für die Taskbar – klicken zum Ausblenden"
                            onClicked: view.toggleTrayRequested(row.modelData.key)
                        }
                        Kirigami.Heading { text: Math.round(row.modelData.pct) + " %"; level: 4; color: view.textTint(row.modelData.pct) }
                    }
                    Meter {
                        Layout.fillWidth: true
                        pct: row.modelData.pct
                        elapsed: row.st.elapsed
                        tint: view.tint(row.modelData.pct)
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        PC3.Label {
                            opacity: 0.7
                            text: {
                                if (!row.modelData.reset) return ""
                                var d = new Date(row.modelData.reset)
                                var soon = (d - Date.now()) < 86400000
                                return "Reset " + (soon ? "" : U.weekdayShort(d) + " ") + Qt.formatTime(d, "hh:mm")
                            }
                        }
                        Item { Layout.fillWidth: true }
                        PC3.Label {
                            visible: row.st.elapsed >= 0
                            color: view.textTint(row.modelData.pct)
                            text: Math.abs(row.st.gap) < row.modelData.window * 0.02 ? "im Takt"
                                  : row.st.gap > 0 ? U.duration(row.st.gap) + " vorgegriffen"
                                                   : U.duration(-row.st.gap) + " ungenutzt"
                        }
                    }
                }
            }
            Kirigami.Separator { Layout.fillWidth: true; visible: view.acc.extra !== null }
            PC3.Label {
                visible: view.acc.extra !== null
                text: view.acc.extra || ""
                font.family: "monospace"
                padding: 8
                background: Rectangle { radius: 8; color: Kirigami.Theme.alternateBackgroundColor }
            }
        }
    }

    Component {
        id: noUsagePage
        ColumnLayout {
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Heading {
                text: view.provider ? view.provider.name : ""
                level: 3
                font.bold: true
                Layout.fillWidth: true
            }
            PC3.Label {
                text: "Für diesen Anbieter gibt es noch keine Verbrauchsauswertung."
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.7
            }
        }
    }

    Component {
        id: usagePage
        ColumnLayout {
            id: usage
            spacing: Kirigami.Units.largeSpacing
            readonly property var agg: U.aggregate(view.provider && view.provider.usage ? view.provider.usage : [], view.rangeDays)
            RowLayout {
                Kirigami.Heading { text: view.provider ? view.provider.name : "Claude"; level: 3; font.bold: true }
                PC3.Label {
                    text: view.usageAccounts > 1 ? view.usageAccounts + " Konten" : (view.acc ? view.acc.plan : "")
                    opacity: 0.7; font.family: "monospace"
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: [{ t: "Heute", n: 1 }, { t: "7 Tage", n: 7 }, { t: "30 Tage", n: 30 },
                            { t: "Monat", n: new Date().getDate() }]
                    PC3.ToolButton {
                        required property var modelData
                        text: modelData.t
                        checkable: true
                        autoExclusive: true
                        checked: view.rangeDays === modelData.n
                        onClicked: view.rangeDays = modelData.n
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.largeSpacing
                Repeater {
                    model: [{ t: "TOKENS", v: U.fmtTokens(usage.agg.total), s: U.fmtTokens(usage.agg.cache) + " davon Cache" },
                            { t: "API-VERGLEICHSWERT", v: U.fmtMoney(usage.agg.value), s: "zu Listenpreisen" }]
                    Rectangle {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: card.implicitHeight + 24
                        radius: 12
                        color: Kirigami.Theme.alternateBackgroundColor
                        ColumnLayout {
                            id: card
                            anchors.fill: parent
                            anchors.margins: 12
                            spacing: 2
                            PC3.Label { text: modelData.t; opacity: 0.7; font.pointSize: Kirigami.Theme.smallFont.pointSize }
                            Kirigami.Heading { text: modelData.v; level: 1 }
                            PC3.Label { text: modelData.s; opacity: 0.7; font.pointSize: Kirigami.Theme.smallFont.pointSize }
                        }
                    }
                }
            }
            BarChart { Layout.fillWidth: true; visible: usage.agg.series.length > 1; series: usage.agg.series }
            Repeater {
                model: usage.agg.models
                ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 0
                    RowLayout {
                        Layout.fillWidth: true
                        Kirigami.Heading { text: modelData.model; level: 4; Layout.fillWidth: true; wrapMode: Text.Wrap }
                        Kirigami.Heading { text: modelData.priced ? U.fmtMoney(modelData.value) : "k. A."; level: 4 }
                    }
                    PC3.Label {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        opacity: 0.7
                        text: U.fmtTokens(modelData.in) + " Input · " + U.fmtTokens(modelData.out) + " Output · " + U.fmtTokens(modelData.cache) + " Cache"
                    }
                    Kirigami.Separator { Layout.fillWidth: true; Layout.topMargin: Kirigami.Units.smallSpacing }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                Kirigami.Heading {
                    text: (view.rangeDays === 1 ? "Heute" : view.rangeDays + " Tage") + " · " + U.fmtTokens(usage.agg.total) + " Tokens"
                    level: 4
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                }
                Kirigami.Heading { text: U.fmtMoney(usage.agg.value); level: 4 }
            }
            PC3.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.7
                font.pointSize: Kirigami.Theme.smallFont.pointSize
                text: "Lokal gezählte Tokens aus den Sitzungsprotokollen"
                      + (view.usageAccounts > 1 ? " aller " + view.usageAccounts + " Konten zusammen (die Protokolle nennen kein Konto)" : "")
                      + " × Listenpreis"
                      + (view.info.priceDate ? " (Stand " + view.info.priceDate + ")" : "")
                      + ", inkl. Cache-Tarife. Keine Abrechnungsdaten – nur, was derselbe Verbrauch über die API gekostet hätte."
                      + (usage.agg.unpriced ? " Modelle ohne Listenpreis sind nicht eingerechnet." : "")
            }
        }
    }

    Timer { interval: 30000; running: true; repeat: true; onTriggered: view.now++ }
}
