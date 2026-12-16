import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support

PlasmoidItem {
    id: root

    property var info: null
    property var updated: null
    // knappstes Limit über alle Anbieter und Konten (nur für die Taskbar aktive Limits)
    readonly property var worstAccount: {
        var best = null, pct = -1
        var list = []
        if (info && info.providers && info.providers.length) {
            for (var p = 0; p < info.providers.length; p++)
                list = list.concat(info.providers[p].accounts || [])
        } else if (info && info.accounts) {
            list = info.accounts
        }
        for (var i = 0; i < list.length; i++)
            for (var j = 0; j < list[i].limits.length; j++) {
                var lim = list[i].limits[j]
                if (lim.inTray === false) continue
                if (lim.pct > pct) { pct = lim.pct; best = list[i] }
            }
        return best
    }
    readonly property real worst: {
        if (!worstAccount) return 0
        var maxPct = 0
        for (var j = 0; j < worstAccount.limits.length; j++) {
            var lim = worstAccount.limits[j]
            if (lim.inTray !== false && lim.pct > maxPct) maxPct = lim.pct
        }
        return maxPct
    }
    readonly property string backendScript: Qt.resolvedUrl("../code/backend.py").toString().replace("file://", "")
    readonly property string command: "python3 " + backendScript

    Plasmoid.status: PlasmaCore.Types.ActiveStatus
    toolTipMainText: "Token Stats"
    toolTipSubText: info ? (worstAccount ? worstAccount.title : (info.providers && info.providers.length ? info.providers[0].name : "Token Stats")) + " " + Math.round(worst) + " %" : "lädt …"

    compactRepresentation: TrayIcon {
        pct: root.worst
        onClicked: root.expanded = !root.expanded
    }
    fullRepresentation: FullView {
        info: root.info
        updated: root.updated
        expanded: root.expanded
        onRefreshRequested: root.refresh()
        onToggleTrayRequested: function (key) { root.toggleTray(key) }
    }

    function refresh() {
        source.disconnectSource(command)
        source.connectSource(command)
    }

    function shellQuote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    property int toggleSeq: 0

    function toggleTray(key) {
        if (!key || !root.info || !root.info.providers) return
        // Optimistisch sofort in root.info umschalten -> 0 ms Reaktion im UI und Tray-Ring
        var next = JSON.parse(JSON.stringify(root.info))
        var newVal = null
        for (var p = 0; p < next.providers.length; p++) {
            var prov = next.providers[p]
            var bestAccPct = null
            for (var a = 0; a < prov.accounts.length; a++) {
                var acc = prov.accounts[a]
                var accPct = null
                for (var l = 0; l < acc.limits.length; l++) {
                    var lim = acc.limits[l]
                    if (lim.key === key) {
                        lim.inTray = (lim.inTray === false)
                        newVal = lim.inTray
                    }
                    if (lim.inTray !== false && (accPct === null || lim.pct > accPct))
                        accPct = lim.pct
                }
                acc.pct = accPct
                if (accPct !== null && (bestAccPct === null || accPct > bestAccPct))
                    bestAccPct = accPct
            }
            prov.pct = bestAccPct
        }
        if (newVal === null) return
        root.info = next
        // Eindeutiger Befehl je Klick (toggleSeq), damit Plasma DataSource wiederholte Klicks nie verschluckt
        root.toggleSeq++
        var cmd = "python3 " + shellQuote(backendScript) + " --set-tray " + shellQuote(key)
                  + " " + (newVal ? "1" : "0") + " " + root.toggleSeq
        toggleSource.connectSource(cmd)
    }

    P5Support.DataSource {
        id: toggleSource
        engine: "executable"
        onNewData: function (sourceName, data) {
            toggleSource.disconnectSource(sourceName)
        }
    }

    P5Support.DataSource {
        id: source
        engine: "executable"
        connectedSources: [root.command]
        interval: 305000   // limits endpoint is rate limited: 300 s minimum (backend.py), a little more for the timer
        onNewData: function (sourceName, data) {
            if (!data["stdout"]) return
            try {
                root.info = JSON.parse(data["stdout"])
                root.updated = new Date()
            } catch (e) {
                console.warn("token stats: bad backend output", e)
            }
        }
    }
}
