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

    function toggleTray(key) {
        if (!key) return
        var cmd = "python3 " + shellQuote(backendScript) + " --toggle-tray " + shellQuote(key)
        toggleSource.disconnectSource(cmd)
        toggleSource.connectSource(cmd)
    }

    P5Support.DataSource {
        id: toggleSource
        engine: "executable"
        onNewData: function (sourceName, data) {
            toggleSource.disconnectSource(sourceName)
            if (!data["stdout"]) return
            try {
                root.info = JSON.parse(data["stdout"])
                root.updated = new Date()
            } catch (e) {
                console.warn("token stats: bad toggle output", e)
            }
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
