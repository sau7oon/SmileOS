import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Layout.fillWidth: true
    Layout.minimumHeight: 40
    Layout.preferredHeight: 40
    Layout.maximumHeight: 40

    readonly property string apiBase: (Plasmoid.configuration && Plasmoid.configuration.apiBase) ? Plasmoid.configuration.apiBase : "http://127.0.0.1:17421"
    readonly property string ctlBin: (Plasmoid.configuration && Plasmoid.configuration.ctlBin) ? Plasmoid.configuration.ctlBin : "__SMILEOS_CTL_BIN__"
    readonly property string smileFont: "VCR OSD Mono"

    readonly property color bgBase: "#000000"
    readonly property color bgSurface: "#0A0A0A"
    readonly property color fgPrimary: "#FFFFFF"
    readonly property color fgMuted: "#9A9A9A"
    readonly property color borderSubtle: "#2E2E2E"
    readonly property color accentRed: "#FF001E"
    readonly property color accentOrange: "#FF7A00"
    readonly property color accentYellow: "#FFD600"

    property var snap: ({})
    property bool online: false
    property bool reqInFlight: false
    property string activePopup: ""
    property string appSearch: ""
    property int selectedAppIdx: 0
    property string selectedDamageCat: ""
    property var installedApps: []
    property bool appsLoaded: false
    property bool vpnConfirmOff: false
    property string powerConfirmAction: ""
    property bool logViewOpen: false
    property string logViewTitle: ""
    property var logViewLines: []
    property bool logViewLoading: false
    property string logViewTarget: "kernel"

    property bool terminalActive: false
    property bool filesActive: false
    property int lastLayoutSeq: -1
    property string layoutCode: ""
    property string layoutName: ""

    readonly property var categoryOrder: ["CORE", "OPTICS", "MEMORY", "STORAGE", "UPLINK", "POWER", "SERVICES", "KERNEL"]

    TaskManager.TasksModel {
        id: tasksModel
        filterByVirtualDesktop: true
        filterByScreen: true
        filterMinimized: false
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

    function recomputeActiveApps() {
        var term = false
        var files = false
        for (var i = 0; i < taskTracker.count; i++) {
            var it = taskTracker.itemAt(i)
            if (!it || !it.isActive) continue
            var aid = (it.appId || "").toLowerCase()
            if (aid.indexOf("konsole") !== -1 || aid.indexOf("terminal") !== -1 || aid.indexOf("kitty") !== -1 || aid.indexOf("alacritty") !== -1) {
                term = true
            }
            if (aid.indexOf("dolphin") !== -1) {
                files = true
            }
        }
        root.terminalActive = term
        root.filesActive = files
    }

    Item {
        visible: false
        Repeater {
            id: taskTracker
            model: tasksModel
            onItemAdded: root.recomputeActiveApps()
            onItemRemoved: root.recomputeActiveApps()
            delegate: Item {
                required property var model
                readonly property bool isActive: model.IsActive !== undefined ? Boolean(model.IsActive) : false
                readonly property string appId: model.AppId !== undefined ? String(model.AppId) : ""
                onIsActiveChanged: root.recomputeActiveApps()
                onAppIdChanged: root.recomputeActiveApps()
            }
        }
    }

    function pad2(n) {
        var x = Math.max(0, Math.floor(Number(n || 0)))
        return x < 10 ? ("0" + x) : String(x)
    }

    function safeDesktopId(id) {
        return /^[A-Za-z0-9@._+-]+\.desktop$/.test(id || "")
    }

    function safeActionId(act) {
        return /^[A-Za-z0-9@._:-]+$/.test(act || "")
    }

    function filteredApps() {
        var q = (root.appSearch || "").trim().toLowerCase()
        if (!q) return root.installedApps
        var out = []
        for (var i = 0; i < root.installedApps.length; i++) {
            var a = root.installedApps[i]
            if ((a.name && a.name.toLowerCase().indexOf(q) !== -1) ||
                (a.cat && a.cat.toLowerCase().indexOf(q) !== -1) ||
                (a.id && a.id.toLowerCase().indexOf(q) !== -1)) {
                out.push(a)
            }
        }
        return out
    }

    function filteredIncidents() {
        var all = root.dmg.incidents || []
        if (!root.selectedDamageCat) return all
        var out = []
        for (var i = 0; i < all.length; i++) {
            if (all[i] && all[i].category === root.selectedDamageCat) {
                out.push(all[i])
            }
        }
        return out
    }

    function subsystemDetailText(cat) {
        var sys = root.snap.system || ({})
        var temps = sys.temps || ({})
        var ram = sys.ram || ({})
        var disk = sys.disk || ({})
        var net = root.snap.net || ({})
        var air = root.snap.air || ({})
        var vpn = root.snap.vpn || ({})
        var fuel = root.snap.fuel || ({})
        var pwr = root.snap.power || ({})
        var catInfo = (root.dmg.categories && root.dmg.categories[cat]) ? root.dmg.categories[cat] : ({})

        if (cat === "CORE") {
            var cpuP = Math.round(sys.cpu_percent || 0)
            var cpuT = (temps.cpu !== undefined && temps.cpu !== null) ? (Math.round(temps.cpu) + "°C") : "N/A"
            var load = (sys.load_1m !== undefined && sys.load_1m !== null) ? Number(sys.load_1m).toFixed(2) : "0.00"
            return "CPU " + cpuP + "%  |  TEMP " + cpuT + "  |  LOAD " + load
        }
        if (cat === "OPTICS") {
            var gpuP = (sys.gpu_percent !== undefined && sys.gpu_percent !== null) ? (Math.round(sys.gpu_percent) + "%") : "N/A"
            var gpuT = (temps.gpu !== undefined && temps.gpu !== null) ? (Math.round(temps.gpu) + "°C") : "N/A"
            return "GPU " + gpuP + "  |  TEMP " + gpuT
        }
        if (cat === "MEMORY") {
            var ramP = Math.round(ram.percent || 0)
            var used = (ram.used_gib !== undefined) ? Number(ram.used_gib).toFixed(1) : "?"
            var tot = (ram.total_gib !== undefined) ? Number(ram.total_gib).toFixed(1) : "?"
            var swp = Math.round(sys.swap_percent || 0)
            return "RAM " + ramP + "% (" + used + "/" + tot + " GiB)  |  SWAP " + swp + "%"
        }
        if (cat === "STORAGE") {
            var dP = (disk.percent !== undefined) ? (Math.round(disk.percent) + "%") : "N/A"
            var dF = (disk.free_gib !== undefined) ? (Number(disk.free_gib).toFixed(1) + " GiB free") : ""
            var nvT = (temps.nvme !== undefined && temps.nvme !== null) ? ("NVMe " + Math.round(temps.nvme) + "°C") : "NVMe N/A"
            return "/ " + dP + (dF ? (" (" + dF + ")") : "") + "  |  " + nvT
        }
        if (cat === "UPLINK") {
            var wifi = air.wifi_enabled === true ? ("Wi-Fi ON" + (net.wifi_ssid ? (" " + net.wifi_ssid) : "")) : (air.wifi_enabled === false ? "Wi-Fi OFF" : "Wi-Fi ?")
            var vpnS = (vpn.label || "VPN OFF") + " (" + (vpn.device || "Meta") + ")"
            return wifi + "  |  " + vpnS + "  |  ↓" + (net.rx_text || "0 B/s") + " ↑" + (net.tx_text || "0 B/s")
        }
        if (cat === "POWER") {
            var batP = (fuel.available && fuel.percent !== undefined) ? (Math.round(fuel.percent) + "% " + (fuel.rank || "")) : "AC DIRECT"
            var pwrW = (fuel.power_draw_w !== undefined && fuel.power_draw_w !== null) ? (fuel.power_draw_w + " W") : "N/A"
            var hlth = (fuel.battery_health_pct !== undefined && fuel.battery_health_pct !== null) ? (Math.round(fuel.battery_health_pct) + "%") : "N/A"
            return batP + "  |  " + pwrW + "  |  HLTH " + hlth + "  |  MODE " + String(pwr.mode || "standard").toUpperCase()
        }
        if (cat === "SERVICES") {
            var fc = Number(catInfo.count || 0)
            return (fc > 0 ? ("Failed units: " + fc) : "Failed units: 0") + "  |  DAEMON: " + (root.online ? "ONLINE" : "OFFLINE")
        }
        if (cat === "KERNEL") {
            var kc = Number(catInfo.count || 0)
            return kc > 0 ? ("Critical kernel events: " + kc) : "Critical kernel events: 0 (noise filtered)"
        }
        return ""
    }

    function actionLabel(act) {
        if (act === "vpn_reconnect") return "RECONNECT VPN"
        if (act === "open_kcm_network") return "NETWORK KCM"
        if (act === "open_sysmon") return "SYS MONITOR"
        if (act === "open_files") return "OPEN FILES"
        if (act === "open_kernel_log") return "KERNEL LOG"
        if (act.indexOf("power_mode:") === 0) return "MODE -> " + act.slice(11).toUpperCase()
        if (act.indexOf("restart_user_unit:") === 0) return "RESTART UNIT"
        if (act.indexOf("open_unit_log:") === 0) return "VIEW LOG"
        return act.toUpperCase()
    }

    readonly property bool isSleeping: !!(root.snap.idle && (root.snap.idle.idle || root.snap.idle.screen_locked))
    readonly property bool onBattery: !!(root.snap.fuel && root.snap.fuel.on_battery)

    function pollIntervalMs() {
        if (root.isSleeping) return 8000
        if (root.onBattery) return 2500
        return 1500
    }

    function fetchTelemetry() {
        if (root.reqInFlight) return
        root.reqInFlight = true
        var xhr = new XMLHttpRequest()
        xhr.open("GET", root.apiBase + "/telemetry")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            root.reqInFlight = false
            if (xhr.status === 200 && xhr.responseText) {
                try {
                    var parsed = JSON.parse(xhr.responseText)
                    root.snap = parsed
                    root.online = true
                    if (parsed.layout && parsed.layout.seq !== undefined) {
                        var seq = Number(parsed.layout.seq)
                        if (root.lastLayoutSeq === -1) {
                            root.lastLayoutSeq = seq
                            root.layoutCode = parsed.layout.code || "US"
                            root.layoutName = parsed.layout.name || ""
                        } else if (seq > root.lastLayoutSeq) {
                            root.lastLayoutSeq = seq
                            root.layoutCode = parsed.layout.code || "US"
                            root.layoutName = parsed.layout.name || ""
                            langOsdDialog.visualParent = damageBtn
                            langOsdDialog.visible = true
                            langOsdTimer.restart()
                        }
                    }
                } catch (e) {
                    root.online = false
                }
            } else {
                root.online = false
            }
        }
        xhr.send()
    }

    function fetchApps() {
        root.appsLoaded = false
        var xhr = new XMLHttpRequest()
        xhr.open("GET", root.apiBase + "/apps")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            root.appsLoaded = true
            if (xhr.status === 200 && xhr.responseText) {
                try {
                    var parsed = JSON.parse(xhr.responseText)
                    root.installedApps = parsed.items || []
                } catch (e) {}
            }
        }
        xhr.send()
    }

    property int execSeq: 0

    Plasma5Support.DataSource {
        id: ctlExec
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            if (data && data["exit code"] !== undefined && data["exit code"] !== 0) {
                console.warn("SmileOS bottombar ctlExec failed:", sourceName, "code=" + data["exit code"], "stderr=" + (data["stderr"] || ""))
            }
            ctlExec.disconnectSource(sourceName)
            root.fetchTelemetry()
        }
    }

    function runCtlCmd(cmd) {
        ctlExec.disconnectSource(cmd)
        ctlExec.connectSource(cmd)
    }

    function runLaunch(target) {
        var allowed = ["dolphin", "konsole", "firefox", "vscode", "kwrite", "sysmon", "settings", "kcm-appearance", "kcm-network", "kcm-power", "kcm-audio", "lock", "suspend"]
        if (allowed.indexOf(target) === -1) return
        root.runCtlCmd("python3 " + root.ctlBin + " launch " + target)
    }

    function runDesktop(desktopId) {
        if (!root.safeDesktopId(desktopId)) return
        root.runCtlCmd("python3 " + root.ctlBin + " launch-desktop " + desktopId)
    }

    function openInlineKernelLog() {
        root.logViewOpen = true
        root.logViewTarget = "kernel"
        root.logViewTitle = "KERNEL LOG // WARNING+"
        root.logViewLoading = true
        root.logViewLines = []
        var xhr = new XMLHttpRequest()
        xhr.open("GET", root.apiBase + "/logs/kernel")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            root.logViewLoading = false
            if (xhr.status === 200 && xhr.responseText) {
                try {
                    var parsed = JSON.parse(xhr.responseText)
                    root.logViewTitle = parsed.title || "KERNEL LOG // WARNING+"
                    root.logViewLines = parsed.lines || []
                    Qt.callLater(function() {
                        if (inlineLogList.count > 0) inlineLogList.positionViewAtEnd()
                    })
                } catch (e) {
                    root.logViewLines = ["Failed to parse kernel log response."]
                }
            } else {
                root.logViewLines = ["Daemon offline or /logs/kernel unavailable."]
            }
        }
        xhr.send()
    }

    function openInlineUnitLog(scope, unit) {
        root.logViewOpen = true
        root.logViewTarget = "unit:" + scope + ":" + unit
        root.logViewTitle = "UNIT LOG // " + unit
        root.logViewLoading = true
        root.logViewLines = []
        var xhr = new XMLHttpRequest()
        xhr.open("GET", root.apiBase + "/logs/unit?scope=" + encodeURIComponent(scope) + "&unit=" + encodeURIComponent(unit))
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            root.logViewLoading = false
            if (xhr.status === 200 && xhr.responseText) {
                try {
                    var parsed = JSON.parse(xhr.responseText)
                    root.logViewTitle = parsed.title || ("UNIT LOG // " + unit)
                    root.logViewLines = parsed.lines || []
                    Qt.callLater(function() {
                        if (inlineLogList.count > 0) inlineLogList.positionViewAtEnd()
                    })
                } catch (e) {
                    root.logViewLines = ["Failed to parse unit log response."]
                }
            } else {
                root.logViewLines = ["Daemon offline or /logs/unit unavailable."]
            }
        }
        xhr.send()
    }

    function refreshInlineLog() {
        if (root.logViewTarget === "kernel") {
            root.openInlineKernelLog()
        } else if (root.logViewTarget.indexOf("unit:") === 0) {
            var parts = root.logViewTarget.split(":")
            if (parts.length >= 3) root.openInlineUnitLog(parts[1], parts.slice(2).join(":"))
        }
    }

    function runDamageAction(act) {
        if (!root.safeActionId(act)) return
        if (act === "open_kernel_log") {
            root.openInlineKernelLog()
            return
        }
        if (act.indexOf("open_unit_log:") === 0) {
            var parts = act.split(":")
            if (parts.length >= 3) {
                root.openInlineUnitLog(parts[1], parts.slice(2).join(":"))
                return
            }
        }
        root.execSeq += 1
        root.runCtlCmd("python3 " + root.ctlBin + " action " + act)
    }

    function runVpnToggle() {
        root.runCtlCmd("python3 " + root.ctlBin + " vpn-toggle")
    }

    function runPowerSystemCmd(kind) {
        if (kind === "reboot") ctlExec.connectSource("systemctl reboot")
        else if (kind === "poweroff") ctlExec.connectSource("systemctl poweroff")
    }

    function togglePopup(name, anchor) {
        if (root.activePopup === name && mainPopup.visible) {
            mainPopup.visible = false
            root.activePopup = ""
            return
        }
        root.vpnConfirmOff = false
        root.powerConfirmAction = ""
        root.activePopup = name
        if (name === "apps") {
            root.appSearch = ""
            root.selectedAppIdx = 0
            root.fetchApps()
            mainPopup.visualParent = appsBtn
            mainPopup.visible = true
            Qt.callLater(function() {
                if (root.activePopup === "apps" && mainPopup.visible) {
                    appSearchField.forceActiveFocus()
                }
            })
            return
        }
        if (name === "damage") {
            root.selectedDamageCat = ""
            root.logViewOpen = false
            mainPopup.visualParent = damageBtn
            mainPopup.visible = true
            return
        }
        if (name === "network" || name === "settings" || name === "power") {
            mainPopup.visualParent = rightSafeAnchor
            mainPopup.visible = true
            return
        }
        mainPopup.visualParent = anchor
        mainPopup.visible = true
    }

    Timer {
        interval: root.pollIntervalMs()
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.fetchTelemetry()
    }

    Timer {
        id: langOsdTimer
        interval: 1500
        repeat: false
        onTriggered: langOsdDialog.visible = false
    }

    readonly property var dmg: root.snap.damage_report || ({ "count": 0, "max_severity": 0, "max_severity_color": "#FFFFFF", "incidents": [], "categories": ({}), "zones": ({}) })
    readonly property int dmgCount: Number(dmg.count || 0)
    readonly property int dmgMaxSev: Number(dmg.max_severity || 0)
    readonly property color dmgColor: dmgMaxSev > 0 ? (dmg.max_severity_color || root.accentYellow) : root.fgPrimary
    readonly property var vpn: root.snap.vpn || ({})
    readonly property var net: root.snap.net || ({})
    readonly property var air: root.snap.air || ({})
    readonly property var meta: root.snap.meta || ({})
    readonly property bool vpnConnected: root.vpn.state === "connected"

    component BarBtn: Rectangle {
        id: b
        property string label: ""
        property string iconGlyph: ""
        property bool activeBtn: false
        signal triggered()

        Layout.preferredHeight: 32
        Layout.preferredWidth: btnRow.implicitWidth + 24
        color: activeBtn ? root.fgPrimary : (bArea.containsMouse ? "#1A1A1A" : root.bgBase)
        border.color: activeBtn ? root.fgPrimary : "transparent"
        border.width: 1

        RowLayout {
            id: btnRow
            anchors.centerIn: parent
            spacing: 8
            Text {
                visible: b.iconGlyph !== ""
                text: b.iconGlyph
                color: b.activeBtn ? "#000000" : root.fgPrimary
                font.family: root.smileFont
                font.pixelSize: 12
                font.bold: true
            }
            Text {
                text: b.label
                color: b.activeBtn ? "#000000" : root.fgPrimary
                font.family: root.smileFont
                font.pixelSize: 13
                font.bold: b.activeBtn
            }
        }

        MouseArea {
            id: bArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: b.triggered()
        }
    }

    component PopupAction: Rectangle {
        id: pa
        property string label: ""
        property string sublabel: ""
        property color accentCol: root.fgPrimary
        property bool inverted: false
        property bool highlighted: false
        signal triggered()

        Layout.fillWidth: true
        Layout.preferredHeight: 30
        implicitHeight: 30
        height: 30
        clip: true
        color: inverted ? accentCol : (paArea.containsMouse ? "#1C1C1C" : (highlighted ? "#1E080B" : root.bgSurface))
        border.color: paArea.containsMouse ? accentCol : (highlighted ? "#E60019" : root.borderSubtle)
        border.width: 1

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: pa.label
                elide: Text.ElideRight
                color: pa.inverted ? "#000000" : pa.accentCol
                font.family: root.smileFont
                font.pixelSize: 11
                font.bold: true
            }
            Text {
                visible: pa.sublabel !== ""
                text: pa.sublabel
                elide: Text.ElideRight
                color: pa.inverted ? "#000000" : root.fgMuted
                font.family: root.smileFont
                font.pixelSize: 10
            }
        }

        MouseArea {
            id: paArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: pa.triggered()
        }
    }

    // Main 40px Bottom Console Bar
    Rectangle {
        id: barRect
        anchors.fill: parent
        color: root.bgBase

        // Safe anchor keeping right-side 340px popups 14px clear of the 272px right SYSTEM panel
        Item {
            id: rightSafeAnchor
            y: 0
            height: parent.height
            width: 340
            x: Math.max(12, parent.width - 272 - 340 - 14)
        }

        // Top 1px white divider
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            height: 1
            color: root.fgPrimary
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 10
            anchors.rightMargin: 10
            anchors.topMargin: 1
            spacing: 4

            // Left Quick Apps
            BarBtn {
                id: appsBtn
                label: "Apps"
                iconGlyph: "⊞"
                activeBtn: root.activePopup === "apps" && mainPopup.visible
                onTriggered: root.togglePopup("apps", appsBtn)
            }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; color: root.borderSubtle }
            BarBtn {
                label: "Terminal"
                iconGlyph: ">_"
                activeBtn: root.terminalActive
                onTriggered: root.runLaunch("konsole")
            }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; color: root.borderSubtle }
            BarBtn {
                label: "Files"
                iconGlyph: "[]"
                activeBtn: root.filesActive
                onTriggered: root.runLaunch("dolphin")
            }

            Item { Layout.fillWidth: true }

            // Center hazard slashes + DAMAGE REPORT [00] button
            RowLayout {
                spacing: 12

                // Left diagonal slashes ///
                Canvas {
                    width: 44
                    height: 22
                    property color slashCol: root.dmgMaxSev >= 2 ? root.dmgColor : root.fgPrimary
                    onSlashColChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = slashCol
                        for (var i = 0; i < 3; i++) {
                            var x = i * 13 + 2
                            ctx.beginPath()
                            ctx.moveTo(x + 7, 2)
                            ctx.lineTo(x + 12, 2)
                            ctx.lineTo(x + 5, 20)
                            ctx.lineTo(x, 20)
                            ctx.closePath()
                            ctx.fill()
                        }
                    }
                }

                Rectangle {
                    id: damageBtn
                    Layout.preferredWidth: dmgRow.implicitWidth + 28
                    Layout.preferredHeight: 30
                    color: (root.activePopup === "damage" && mainPopup.visible) ? root.dmgColor : (dmgArea.containsMouse ? "#1A1A1A" : root.bgBase)
                    border.color: root.dmgColor
                    border.width: root.dmgMaxSev >= 3 ? 2 : 1

                    RowLayout {
                        id: dmgRow
                        anchors.centerIn: parent
                        spacing: 8

                        Text {
                            text: "◈"
                            color: (root.activePopup === "damage" && mainPopup.visible) ? "#000000" : root.dmgColor
                            font.family: root.smileFont
                            font.pixelSize: 13
                        }
                        Text {
                            text: "DAMAGE REPORT [" + root.pad2(root.dmgCount) + "]"
                            color: (root.activePopup === "damage" && mainPopup.visible) ? "#000000" : root.dmgColor
                            font.family: root.smileFont
                            font.pixelSize: 13
                            font.bold: true
                            font.letterSpacing: 0.9
                        }
                    }

                    MouseArea {
                        id: dmgArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.togglePopup("damage", damageBtn)
                    }
                }

                // Right diagonal slashes ///
                Canvas {
                    width: 44
                    height: 22
                    property color slashCol: root.dmgMaxSev >= 2 ? root.dmgColor : root.fgPrimary
                    onSlashColChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d")
                        ctx.clearRect(0, 0, width, height)
                        ctx.fillStyle = slashCol
                        for (var i = 0; i < 3; i++) {
                            var x = i * 13 + 2
                            ctx.beginPath()
                            ctx.moveTo(x, 2)
                            ctx.lineTo(x + 5, 2)
                            ctx.lineTo(x + 12, 20)
                            ctx.lineTo(x + 7, 20)
                            ctx.closePath()
                            ctx.fill()
                        }
                    }
                }
            }

            Item { Layout.fillWidth: true }

            // Right utility buttons
            BarBtn {
                id: netBtn
                label: "Network"
                iconGlyph: "◎"
                activeBtn: root.activePopup === "network" && mainPopup.visible
                onTriggered: root.togglePopup("network", netBtn)
            }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; color: root.borderSubtle }
            BarBtn {
                id: settingsBtn
                label: "Settings"
                iconGlyph: "⚙"
                activeBtn: root.activePopup === "settings" && mainPopup.visible
                onTriggered: root.togglePopup("settings", settingsBtn)
            }
            Rectangle { Layout.preferredWidth: 1; Layout.preferredHeight: 20; color: root.borderSubtle }
            BarBtn {
                id: powerBtn
                label: "Power"
                iconGlyph: "⏻"
                activeBtn: root.activePopup === "power" && mainPopup.visible
                onTriggered: root.togglePopup("power", powerBtn)
            }
        }
    }

    // Main Multi-mode Popup Dialog
    PlasmaCore.Dialog {
        id: mainPopup
        location: PlasmaCore.Types.BottomEdge
        hideOnWindowDeactivate: true
        backgroundHints: PlasmaCore.Dialog.NoBackground
        visible: false

        onVisibleChanged: {
            if (!visible) {
                root.activePopup = ""
                root.selectedDamageCat = ""
                root.logViewOpen = false
                root.vpnConfirmOff = false
                root.powerConfirmAction = ""
            }
        }

        mainItem: Rectangle {
            readonly property bool isDamage: root.activePopup === "damage"
            width: isDamage ? 640 : 340
            height: isDamage ? 500 : Math.min(460, Math.max(150, popupInner.implicitHeight + 24))
            Layout.preferredWidth: width
            Layout.preferredHeight: height
            color: root.bgBase
            border.color: isDamage ? root.dmgColor : root.fgPrimary
            border.width: 1

            // DAMAGE REPORT 640x460 Panel
            RowLayout {
                visible: root.activePopup === "damage"
                anchors.fill: parent
                anchors.margins: 12
                spacing: 12

                // Left column: V1 schematic + clickable 8 categories summary grid
                ColumnLayout {
                    Layout.preferredWidth: 224
                    Layout.fillHeight: true
                    spacing: 8

                    Text {
                        text: "DAMAGE REPORT [" + root.pad2(root.dmgCount) + "]"
                        color: root.dmgColor
                        font.family: root.smileFont
                        font.pixelSize: 13
                        font.bold: true
                    }

                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 240
                        color: root.bgSurface
                        border.color: root.borderSubtle
                        border.width: 1

                        V1Schematic {
                            anchors.centerIn: parent
                            width: Math.min(parent.width - 12, (parent.height - 12) * (240 / 288))
                            height: width * (288 / 240)
                            zones: root.dmg.zones || ({})
                        }
                    }

                    GridLayout {
                        Layout.fillWidth: true
                        columns: 2
                        rowSpacing: 4
                        columnSpacing: 4

                        Repeater {
                            model: root.categoryOrder
                            delegate: Rectangle {
                                required property string modelData
                                readonly property var info: (root.dmg.categories && root.dmg.categories[modelData]) ? root.dmg.categories[modelData] : ({})
                                readonly property int sev: Number(info.severity || 0)
                                readonly property color cCol: info.color || root.fgPrimary
                                readonly property bool isSel: root.selectedDamageCat === modelData

                                Layout.fillWidth: true
                                Layout.preferredHeight: 24
                                color: isSel ? "#1E080B" : (catMouse.containsMouse ? "#151515" : root.bgSurface)
                                border.color: isSel ? "#E60019" : (sev > 0 ? cCol : (catMouse.containsMouse ? root.fgPrimary : root.borderSubtle))
                                border.width: 1

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 6
                                    anchors.rightMargin: 6
                                    Text {
                                        text: modelData
                                        color: isSel ? root.fgPrimary : (sev > 0 ? cCol : root.fgPrimary)
                                        font.family: root.smileFont
                                        font.pixelSize: 9
                                        font.bold: true
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: sev > 0 ? ("[" + info.count + "]") : "OK"
                                        color: sev > 0 ? cCol : root.fgMuted
                                        font.family: root.smileFont
                                        font.pixelSize: 9
                                    }
                                }

                                MouseArea {
                                    id: catMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: {
                                        root.logViewOpen = false
                                        root.selectedDamageCat = (root.selectedDamageCat === modelData) ? "" : modelData
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.selectedDamageCat ? ("FILTER: " + root.selectedDamageCat + " (click to clear)") : "Click a subsystem tile to inspect"
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 9
                        elide: Text.ElideRight
                    }
                }

                Rectangle { width: 1; Layout.fillHeight: true; color: root.borderSubtle }

                // Right column: Pinned header + incidents or live 8-subsystem diagnostics + quick actions
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: {
                                if (root.logViewOpen) {
                                    return root.logViewTitle || "KERNEL LOG"
                                }
                                if (root.selectedDamageCat) {
                                    return root.selectedDamageCat + " // DIAGNOSTICS"
                                }
                                if (root.dmgCount > 0) {
                                    return "ACTIVE INCIDENTS [" + root.pad2(root.dmgCount) + "]"
                                }
                                var integ = root.snap.integrity || ({})
                                return "ALL SYSTEMS OPERATIONAL // RANK " + (integ.rank || "P")
                            }
                            color: root.dmgCount > 0 ? root.dmgColor : root.fgPrimary
                            font.family: root.smileFont
                            font.pixelSize: 12
                            font.bold: true
                        }
                        Rectangle {
                            Layout.preferredWidth: 52
                            Layout.preferredHeight: 22
                            implicitWidth: 52
                            implicitHeight: 22
                            color: closeArea.containsMouse ? root.fgPrimary : root.bgSurface
                            border.color: root.fgPrimary
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: "CLOSE"
                                color: closeArea.containsMouse ? "#000000" : root.fgPrimary
                                font.family: root.smileFont
                                font.pixelSize: 9
                                font.bold: true
                            }
                            MouseArea {
                                id: closeArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mainPopup.visible = false
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }

                    // Inline scrollable log viewer (KERNEL LOG / UNIT LOG, zero Konsole)
                    Rectangle {
                        visible: root.logViewOpen
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        color: "#050505"
                        border.color: root.borderSubtle
                        border.width: 1
                        clip: true

                        Text {
                            visible: root.logViewLoading
                            anchors.centerIn: parent
                            text: "LOADING LOGS..."
                            color: root.fgMuted
                            font.family: root.smileFont
                            font.pixelSize: 10
                        }

                        ListView {
                            id: inlineLogList
                            visible: !root.logViewLoading
                            anchors.fill: parent
                            anchors.margins: 6
                            clip: true
                            spacing: 3
                            model: root.logViewLines

                            delegate: Text {
                                required property string modelData
                                width: inlineLogList.width
                                wrapMode: Text.WrapAnywhere
                                text: modelData
                                color: {
                                    var s = (modelData || "").toLowerCase()
                                    if (s.indexOf("error") !== -1 || s.indexOf("crit") !== -1 || s.indexOf("fail") !== -1 || s.indexOf("panic") !== -1 || s.indexOf("oom") !== -1) return "#FF3344"
                                    if (s.indexOf("warn") !== -1 || s.indexOf("tdx") !== -1 || s.indexOf("throttl") !== -1 || s.indexOf("truncat") !== -1) return "#FFD600"
                                    return "#D8D8D8"
                                }
                                font.family: root.smileFont
                                font.pixelSize: 10
                            }
                        }
                    }

                    // Live subsystem diagnostics when there are no active incidents for current filter
                    ListView {
                        id: diagLiveList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 4
                        visible: !root.logViewOpen && root.filteredIncidents().length === 0
                        model: root.selectedDamageCat ? [root.selectedDamageCat] : root.categoryOrder

                        delegate: Rectangle {
                            required property string modelData
                            readonly property var cInfo: (root.dmg.categories && root.dmg.categories[modelData]) ? root.dmg.categories[modelData] : ({})
                            readonly property int sev: Number(cInfo.severity || 0)
                            readonly property color cCol: sev > 0 ? (cInfo.color || root.accentYellow) : root.fgPrimary

                            width: diagLiveList.width
                            implicitHeight: diagRowCol.implicitHeight + 10
                            height: implicitHeight
                            color: root.bgSurface
                            border.color: sev > 0 ? cCol : root.borderSubtle
                            border.width: 1

                            ColumnLayout {
                                id: diagRowCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 5
                                spacing: 3

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        text: modelData
                                        color: cCol
                                        font.family: root.smileFont
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: sev > 0 ? ("[" + (cInfo.severity_name || "ISSUE") + "]") : "[OK]"
                                        color: sev > 0 ? cCol : "#B8B8B8"
                                        font.family: root.smileFont
                                        font.pixelSize: 9
                                        font.bold: true
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: root.subsystemDetailText(modelData)
                                    color: root.fgMuted
                                    font.family: root.smileFont
                                    font.pixelSize: 10
                                }
                            }
                        }
                    }

                    // Active incident cards when present
                    ListView {
                        id: incListView
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 8
                        visible: !root.logViewOpen && root.filteredIncidents().length > 0
                        model: root.filteredIncidents()

                        delegate: Rectangle {
                            required property var modelData
                            width: incListView.width
                            implicitHeight: incCol.implicitHeight + 14
                            height: implicitHeight
                            color: root.bgSurface
                            border.color: modelData.color || root.accentYellow
                            border.width: 1

                            ColumnLayout {
                                id: incCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                anchors.margins: 7
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Text {
                                        text: "[" + modelData.severity_name + "]"
                                        color: modelData.color || root.accentYellow
                                        font.family: root.smileFont
                                        font.pixelSize: 10
                                        font.bold: true
                                    }
                                    Text {
                                        text: modelData.category || ""
                                        color: root.fgPrimary
                                        font.family: root.smileFont
                                        font.pixelSize: 10
                                    }
                                    Item { Layout.fillWidth: true }
                                    Text {
                                        text: modelData.detected_at_str || ""
                                        color: root.fgMuted
                                        font.family: root.smileFont
                                        font.pixelSize: 9
                                    }
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: modelData.title || ""
                                    color: root.fgPrimary
                                    font.family: root.smileFont
                                    font.pixelSize: 11
                                    font.bold: true
                                }

                                Text {
                                    Layout.fillWidth: true
                                    wrapMode: Text.Wrap
                                    text: modelData.reason || ""
                                    color: root.fgMuted
                                    font.family: root.smileFont
                                    font.pixelSize: 10
                                }

                                Text {
                                    visible: (modelData.log_excerpt || "") !== ""
                                    Layout.fillWidth: true
                                    wrapMode: Text.WrapAnywhere
                                    text: modelData.log_excerpt || ""
                                    color: "#CCCCCC"
                                    font.family: root.smileFont
                                    font.pixelSize: 9
                                }

                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    visible: (modelData.actions || []).length > 0

                                    Repeater {
                                        model: modelData.actions || []
                                        delegate: Rectangle {
                                            required property string modelData
                                            width: actLbl.implicitWidth + 12
                                            height: 20
                                            color: actM.containsMouse ? root.fgPrimary : root.bgBase
                                            border.color: root.fgPrimary
                                            border.width: 1
                                            Text {
                                                id: actLbl
                                                anchors.centerIn: parent
                                                text: root.actionLabel(modelData)
                                                color: actM.containsMouse ? "#000000" : root.fgPrimary
                                                font.family: root.smileFont
                                                font.pixelSize: 9
                                                font.bold: true
                                            }
                                            MouseArea {
                                                id: actM
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                cursorShape: Qt.PointingHandCursor
                                                onClicked: root.runDamageAction(modelData)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // Bottom quick-actions bar for DAMAGE REPORT
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 6

                        PopupAction {
                            label: "SYS MONITOR"
                            Layout.preferredHeight: 26
                            implicitHeight: 26
                            height: 26
                            onTriggered: {
                                root.runDamageAction("open_sysmon")
                                mainPopup.visible = false
                            }
                        }
                        PopupAction {
                            label: root.logViewOpen ? "BACK TO STATUS" : "KERNEL LOG"
                            inverted: root.logViewOpen
                            Layout.preferredHeight: 26
                            implicitHeight: 26
                            height: 26
                            onTriggered: {
                                if (root.logViewOpen) root.logViewOpen = false
                                else root.openInlineKernelLog()
                            }
                        }
                        PopupAction {
                            label: "REFRESH"
                            Layout.preferredHeight: 26
                            implicitHeight: 26
                            height: 26
                            onTriggered: root.logViewOpen ? root.refreshInlineLog() : root.fetchTelemetry()
                        }
                    }
                }
            }

            // Standard popups (Apps / Network / Settings / Power)
            ColumnLayout {
                id: popupInner
                visible: root.activePopup !== "damage"
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.margins: 12
                spacing: 8

                Text {
                    text: root.activePopup.toUpperCase()
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 14
                    font.bold: true
                    font.letterSpacing: 1.0
                }
                Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }

                // APPS
                ColumnLayout {
                    visible: root.activePopup === "apps"
                    Layout.fillWidth: true
                    spacing: 6

                    QQC2.TextField {
                        id: appSearchField
                        Layout.fillWidth: true
                        Layout.preferredHeight: 30
                        placeholderText: "Search applications... (Enter to launch)"
                        placeholderTextColor: root.fgMuted
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 11
                        text: root.appSearch
                        onTextChanged: {
                            root.appSearch = text
                            root.selectedAppIdx = 0
                        }
                        onAccepted: {
                            var list = root.filteredApps()
                            if (list.length > 0) {
                                var idx = (root.selectedAppIdx >= 0 && root.selectedAppIdx < list.length) ? root.selectedAppIdx : 0
                                root.runDesktop(list[idx].id)
                                mainPopup.visible = false
                            }
                        }
                        Keys.onDownPressed: {
                            var list = root.filteredApps()
                            if (list.length > 0) {
                                root.selectedAppIdx = Math.min(list.length - 1, root.selectedAppIdx + 1)
                                appsListView.positionViewAtIndex(root.selectedAppIdx, ListView.Contain)
                            }
                        }
                        Keys.onUpPressed: {
                            if (root.selectedAppIdx > 0) {
                                root.selectedAppIdx = root.selectedAppIdx - 1
                                appsListView.positionViewAtIndex(root.selectedAppIdx, ListView.Contain)
                            }
                        }
                        Keys.onEscapePressed: mainPopup.visible = false
                        background: Rectangle {
                            color: root.bgSurface
                            border.color: parent.activeFocus ? "#E60019" : root.borderSubtle
                            border.width: 1
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 288
                        clip: true

                        ListView {
                            id: appsListView
                            anchors.fill: parent
                            clip: true
                            spacing: 4
                            visible: root.filteredApps().length > 0
                            model: root.filteredApps()
                            delegate: PopupAction {
                                required property int index
                                required property var modelData
                                width: appsListView.width
                                height: 32
                                implicitHeight: 32
                                label: modelData.name || ""
                                sublabel: modelData.cat || ""
                                highlighted: index === root.selectedAppIdx
                                onTriggered: {
                                    root.runDesktop(modelData.id)
                                    mainPopup.visible = false
                                }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: root.filteredApps().length === 0
                            text: root.appsLoaded ? "No matching applications" : "Loading applications..."
                            color: root.fgMuted
                            font.family: root.smileFont
                            font.pixelSize: 11
                        }
                    }
                }

                // NETWORK (with 2-step VPN Safe Guard!)
                ColumnLayout {
                    visible: root.activePopup === "network"
                    Layout.fillWidth: true
                    spacing: 6

                    Text {
                        text: "WIFI: " + (root.air.wifi_enabled === true ? ("ON" + (root.net.wifi_ssid ? (" // " + root.net.wifi_ssid) : "")) : (root.air.wifi_enabled === false ? "OFF" : "UNKNOWN"))
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 11
                    }
                    Text {
                        text: "RATE: ↓ " + (root.net.rx_text || "0 B/s") + "  |  ↑ " + (root.net.tx_text || "0 B/s")
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 11
                    }
                    Text {
                        text: "VPN: " + (root.vpn.label || "VPN OFF") + " (" + (root.vpn.device || "Meta") + ")"
                        color: root.vpnConnected ? root.fgPrimary : (root.vpn.desired_state === true ? root.accentOrange : root.accentYellow)
                        font.family: root.smileFont
                        font.pixelSize: 11
                        font.bold: true
                    }

                    PopupAction {
                        visible: !root.vpnConnected
                        label: "RECONNECT / ENABLE VPN"
                        sublabel: "START"
                        inverted: true
                        accentCol: root.fgPrimary
                        onTriggered: root.runVpnToggle()
                    }

                    PopupAction {
                        visible: root.vpnConnected && !root.vpnConfirmOff
                        label: "DISABLE VPN (SAFE GUARD)"
                        sublabel: "PROTECTED"
                        accentCol: root.accentYellow
                        onTriggered: root.vpnConfirmOff = true
                    }

                    Rectangle {
                        visible: root.vpnConnected && root.vpnConfirmOff
                        Layout.fillWidth: true
                        implicitHeight: sgCol.implicitHeight + 12
                        color: "#1A0505"
                        border.color: root.accentRed
                        border.width: 1

                        ColumnLayout {
                            id: sgCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 6

                            Text {
                                Layout.fillWidth: true
                                wrapMode: Text.WordWrap
                                text: "SAFE GUARD: отключение VPN может разорвать текущую рабочую сессию."
                                color: root.accentYellow
                                font.family: root.smileFont
                                font.pixelSize: 10
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                PopupAction {
                                    label: "CANCEL"
                                    onTriggered: root.vpnConfirmOff = false
                                }
                                PopupAction {
                                    label: "CONFIRM OFF"
                                    accentCol: root.accentRed
                                    inverted: true
                                    onTriggered: {
                                        root.vpnConfirmOff = false
                                        root.runVpnToggle()
                                    }
                                }
                            }
                        }
                    }

                    PopupAction {
                        label: "OPEN NETWORK SETTINGS"
                        onTriggered: {
                            root.runLaunch("kcm-network")
                            mainPopup.visible = false
                        }
                    }
                }

                // SETTINGS
                ColumnLayout {
                    visible: root.activePopup === "settings"
                    Layout.fillWidth: true
                    spacing: 5

                    PopupAction { label: "SYSTEM SETTINGS"; onTriggered: { root.runLaunch("settings"); mainPopup.visible = false } }
                    PopupAction { label: "APPEARANCE"; onTriggered: { root.runLaunch("kcm-appearance"); mainPopup.visible = false } }
                    PopupAction { label: "NETWORK"; onTriggered: { root.runLaunch("kcm-network"); mainPopup.visible = false } }
                    PopupAction { label: "POWER"; onTriggered: { root.runLaunch("kcm-power"); mainPopup.visible = false } }
                    PopupAction { label: "AUDIO"; onTriggered: { root.runLaunch("kcm-audio"); mainPopup.visible = false } }
                    PopupAction { label: "SYSTEM MONITOR"; onTriggered: { root.runLaunch("sysmon"); mainPopup.visible = false } }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }
                    Text {
                        text: (root.meta.brand || "SmileOS") + " " + (root.meta.version || "0.1.0-alpha") + " // " + (root.meta.codename || "V1")
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 10
                    }
                }

                // POWER (with confirmation for Reboot/Shutdown)
                ColumnLayout {
                    visible: root.activePopup === "power"
                    Layout.fillWidth: true
                    spacing: 5

                    PopupAction { label: "LOCK SESSION"; onTriggered: { root.runLaunch("lock"); mainPopup.visible = false } }
                    PopupAction { label: "SUSPEND"; onTriggered: { root.runLaunch("suspend"); mainPopup.visible = false } }
                    PopupAction { label: "REBOOT"; accentCol: root.accentYellow; onTriggered: root.powerConfirmAction = "reboot" }
                    PopupAction { label: "SHUTDOWN"; accentCol: root.accentRed; onTriggered: root.powerConfirmAction = "poweroff" }

                    Rectangle {
                        visible: root.powerConfirmAction !== ""
                        Layout.fillWidth: true
                        implicitHeight: pwrConfCol.implicitHeight + 12
                        color: "#1A0505"
                        border.color: root.powerConfirmAction === "poweroff" ? root.accentRed : root.accentYellow
                        border.width: 1

                        ColumnLayout {
                            id: pwrConfCol
                            anchors.fill: parent
                            anchors.margins: 6
                            spacing: 6
                            Text {
                                text: "CONFIRM " + root.powerConfirmAction.toUpperCase() + "?"
                                color: root.fgPrimary
                                font.family: root.smileFont
                                font.pixelSize: 11
                                font.bold: true
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                PopupAction { label: "CANCEL"; onTriggered: root.powerConfirmAction = "" }
                                PopupAction {
                                    label: "EXECUTE"
                                    accentCol: root.powerConfirmAction === "poweroff" ? root.accentRed : root.accentYellow
                                    inverted: true
                                    onTriggered: {
                                        var act = root.powerConfirmAction
                                        root.powerConfirmAction = ""
                                        mainPopup.visible = false
                                        root.runPowerSystemCmd(act)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    // Keyboard Layout Switch OSD (carried over from TomcatOS)
    PlasmaCore.Dialog {
        id: langOsdDialog
        visible: false
        location: PlasmaCore.Types.BottomEdge
        type: PlasmaCore.Dialog.OnScreenDisplay
        flags: Qt.ToolTip | Qt.WindowDoesNotAcceptFocus | Qt.WindowTransparentForInput
        hideOnWindowDeactivate: false
        backgroundHints: PlasmaCore.Dialog.NoBackground

        mainItem: Rectangle {
            width: 210
            height: 34
            Layout.preferredWidth: 210
            Layout.preferredHeight: 34
            color: root.bgBase
            border.color: root.fgPrimary
            border.width: 1

            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 12
                anchors.rightMargin: 12
                spacing: 8

                Rectangle { width: 6; height: 6; color: root.accentRed }
                Text {
                    text: "INPUT // " + root.layoutCode
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 12
                    font.bold: true
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideRight
                    text: root.layoutName
                    color: root.fgMuted
                    font.family: root.smileFont
                    font.pixelSize: 10
                }
            }
        }
    }
}
