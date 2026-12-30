import QtQuick
import QtQuick.Layouts
import QtQuick.Window
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Layout.minimumWidth: 36
    Layout.fillWidth: true
    Layout.maximumWidth: 296
    Layout.fillHeight: true

    readonly property var hostWindow: Window.window
    readonly property bool isCollapsed: root.width > 0 && root.width <= 80
    property bool manualCollapsed: false
    property bool autoCollapsedByFs: false
    property bool hasFullscreenApp: false
    property int execSeq: 0
    property bool clickFlash: false
    property bool resizeInFlight: false

    Timer {
        id: flashTimer
        interval: 250
        repeat: false
        onTriggered: root.clickFlash = false
    }

    Timer {
        id: resizeGuardTimer
        interval: 350
        repeat: false
        onTriggered: root.resizeInFlight = false
    }

    TaskManager.TasksModel {
        id: tasksModel
        filterByVirtualDesktop: true
        filterByScreen: true
        filterMinimized: true
        groupMode: TaskManager.TasksModel.GroupDisabled
    }

    function recomputeFullscreen() {
        var found = false
        for (var i = 0; i < fsTracker.count; i++) {
            var it = fsTracker.itemAt(i)
            if (it && !it.isMin && it.isFull) {
                found = true
                break
            }
        }
        if (found === root.hasFullscreenApp) return
        root.hasFullscreenApp = found
        if (found) {
            if (!root.isCollapsed) {
                root.autoCollapsedByFs = true
                root.applyCollapsed(true)
            }
        } else {
            if (root.autoCollapsedByFs && !root.manualCollapsed) {
                root.autoCollapsedByFs = false
                root.applyCollapsed(false)
            }
        }
    }

    Item {
        visible: false
        Repeater {
            id: fsTracker
            model: tasksModel
            onItemAdded: root.recomputeFullscreen()
            onItemRemoved: root.recomputeFullscreen()
            delegate: Item {
                required property var model
                readonly property bool isFull: model.IsFullScreen !== undefined ? Boolean(model.IsFullScreen) : false
                readonly property bool isMin: model.IsMinimized !== undefined ? Boolean(model.IsMinimized) : false
                onIsFullChanged: root.recomputeFullscreen()
                onIsMinChanged: root.recomputeFullscreen()
            }
        }
    }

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
    property var rulesList: []
    property bool online: false
    property bool reqInFlight: false
    property bool rulesPopupOpen: false
    property bool logPaused: false
    property string lastV1LogSig: ""

    ListModel {
        id: v1LogModel
    }

    function escHtml(s) {
        return String(s || "")
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
    }

    function syncV1Log(entries) {
        var arr = Array.isArray(entries) ? entries : []
        var parts = []
        for (var i = 0; i < arr.length; i++) {
            var e = arr[i] || ({})
            parts.push((e.ts || "") + "|" + (e.tag || "") + "|" + (e.msg || ""))
        }
        var sig = parts.join("\n")
        if (sig === root.lastV1LogSig) return
        root.lastV1LogSig = sig

        for (var j = 0; j < arr.length; j++) {
            var item = arr[j] || ({})
            var row = {
                ts: String(item.ts || ""),
                tag: String(item.tag || "SYS"),
                sev: String(item.sev || "OK"),
                tagColor: String(item.color || "#9A9A9A"),
                msgColor: String(item.msg_color || "#B0B0B0"),
                msg: String(item.msg || "")
            }
            if (j < v1LogModel.count) {
                v1LogModel.set(j, row)
            } else {
                v1LogModel.append(row)
            }
        }
        if (v1LogModel.count > arr.length) {
            v1LogModel.remove(arr.length, v1LogModel.count - arr.length)
        }
        if (!root.logPaused) {
            Qt.callLater(function() {
                if (typeof v1LogList !== "undefined" && v1LogList && v1LogList.count > 0) {
                    v1LogList.positionViewAtEnd()
                }
            })
        }
    }

    readonly property bool isSleeping: !!(root.snap.idle && (root.snap.idle.idle || root.snap.idle.screen_locked))
    readonly property bool onBattery: !!(root.snap.fuel && root.snap.fuel.on_battery)

    function pollIntervalMs() {
        if (root.isSleeping) return 8000
        if (root.onBattery) return 3000
        return 2000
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
                    root.snap = JSON.parse(xhr.responseText)
                    root.online = true
                    root.syncV1Log(root.snap.v1_log)
                } catch (e) {
                    root.online = false
                }
            } else {
                root.online = false
            }
        }
        xhr.send()
    }

    function fetchRules() {
        var xhr = new XMLHttpRequest()
        xhr.open("GET", root.apiBase + "/rules")
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            if (xhr.status === 200 && xhr.responseText) {
                try {
                    var parsed = JSON.parse(xhr.responseText)
                    root.rulesList = parsed.rules || []
                } catch (e) {}
            }
        }
        xhr.send()
    }

    Plasma5Support.DataSource {
        id: ctlExec
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            if (data && data["exit code"] !== undefined && data["exit code"] !== 0) {
                console.warn("SmileOS ctlExec failed:", sourceName, "code=" + data["exit code"], "stderr=" + (data["stderr"] || ""))
            }
            ctlExec.disconnectSource(sourceName)
            root.fetchTelemetry()
        }
    }

    function setPowerMode(mode) {
        var allowed = ["survival", "standard", "overdrive", "auto"]
        if (allowed.indexOf(mode) === -1) return
        var cmd = "python3 " + root.ctlBin + " power-set " + mode
        ctlExec.disconnectSource(cmd)
        ctlExec.connectSource(cmd)
    }

    function applyCollapsed(collapsed) {
        var target = collapsed ? 40 : 272
        root.resizeInFlight = true
        resizeGuardTimer.restart()
        Qt.callLater(function() {
            var win = root.hostWindow
            if (win && win.thickness !== undefined) {
                win.thickness = target
            }
            root.execSeq += 1
            var cmd = "/usr/bin/python3 " + root.ctlBin + " panel-width right " + target + " " + root.execSeq
            ctlExec.connectSource(cmd)
        })
    }

    function toggleRightPanelManual() {
        if (root.resizeInFlight) return
        var nextCollapsed = !root.isCollapsed
        root.manualCollapsed = nextCollapsed
        root.autoCollapsedByFs = false
        root.clickFlash = true
        flashTimer.restart()
        root.applyCollapsed(nextCollapsed)
    }

    function modeGlyph(m) {
        if (m === "survival") return "S"
        if (m === "overdrive") return "II"
        if (m === "auto") return "A"
        return "I"
    }

    component MetricRow: RowLayout {
        property string metricLabel: ""
        property string metricValue: ""
        property var metricPoints: []
        property real minVal: 0
        property real maxVal: 100
        property color metricColor: root.fgPrimary

        Layout.fillWidth: true
        Layout.preferredHeight: 20
        spacing: 6

        Text {
            Layout.preferredWidth: 40
            text: parent.metricLabel
            color: root.fgMuted
            font.family: root.smileFont
            font.pixelSize: 12
        }
        Text {
            Layout.preferredWidth: 46
            horizontalAlignment: Text.AlignRight
            text: parent.metricValue
            color: parent.metricColor
            font.family: root.smileFont
            font.pixelSize: 12
        }
        Sparkline {
            Layout.fillWidth: true
            Layout.preferredHeight: 16
            points: parent.metricPoints
            minValue: parent.minVal
            maxValue: parent.maxVal
            lineColor: parent.metricColor
            baselineColor: root.borderSubtle
        }
    }

    Timer {
        interval: root.pollIntervalMs()
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.fetchTelemetry()
    }

    readonly property var sys: root.snap.system || ({})
    readonly property var hist: root.snap.history || ({})
    readonly property var temps: sys.temps || ({})
    readonly property var net: root.snap.net || ({})
    readonly property var vpn: root.snap.vpn || ({})
    readonly property var fuel: root.snap.fuel || ({})
    readonly property var power: root.snap.power || ({})
    readonly property var dmg: root.snap.damage_report || ({})

    readonly property int cpuPct: Math.round(sys.cpu_percent || 0)
    readonly property int ramPct: Math.round((sys.ram && sys.ram.percent !== undefined) ? sys.ram.percent : 0)
    readonly property bool hasGpu: sys.gpu_percent !== undefined && sys.gpu_percent !== null
    readonly property int gpuPct: hasGpu ? Math.round(sys.gpu_percent) : 0
    readonly property bool hasTemp: temps.cpu !== undefined && temps.cpu !== null
    readonly property int tempC: hasTemp ? Math.round(temps.cpu) : 0

    readonly property bool vpnDropped: !!(root.vpn.desired_state === true && root.vpn.state !== "connected")
    readonly property string activeMode: (root.power.mode || "standard").toLowerCase()
    readonly property int batHealth: (root.fuel.battery_health_pct !== undefined && root.fuel.battery_health_pct !== null) ? Math.round(root.fuel.battery_health_pct) : -1

    function fuelRankPixelSize(rankStr) {
        var len = (rankStr || "").length
        if (len >= 11) return 26
        if (len >= 9) return 30
        return 34
    }

    Rectangle {
        anchors.fill: parent
        color: root.bgBase

        // Left 1px white border separator
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: root.fgPrimary
        }

        // Persistent toggle button (always visible at top-right -> never wedged by hiding inside onClicked)
        Rectangle {
            id: panelToggleBtn
            z: 50
            width: 28
            height: 22
            anchors.top: parent.top
            anchors.topMargin: 10
            anchors.right: parent.right
            anchors.rightMargin: root.isCollapsed ? 6 : 14
            color: toggleMouse.containsMouse ? root.fgPrimary : root.bgSurface
            border.color: root.clickFlash ? root.accentYellow : (toggleMouse.containsMouse ? root.fgPrimary : "#888888")
            border.width: 1

            Text {
                anchors.centerIn: parent
                text: root.isCollapsed ? "«" : "»"
                color: toggleMouse.containsMouse ? "#000000" : root.fgPrimary
                font.family: root.smileFont
                font.pixelSize: 12
                font.bold: true
            }

            MouseArea {
                id: toggleMouse
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleRightPanelManual()
            }
        }

        // Collapsed 40px slim vertical mini-HUD strip
        Item {
            visible: root.isCollapsed
            anchors.fill: parent
            anchors.leftMargin: 1

            MouseArea {
                z: 0
                anchors.fill: parent
                anchors.topMargin: 36
                acceptedButtons: Qt.LeftButton
                cursorShape: Qt.PointingHandCursor
                onClicked: root.toggleRightPanelManual()
            }

            ColumnLayout {
                z: 1
                anchors.fill: parent
                anchors.topMargin: 42
                anchors.bottomMargin: 12
                spacing: 14

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 6
                    Layout.preferredHeight: 6
                    implicitWidth: 6
                    implicitHeight: 6
                    color: root.online ? root.fgPrimary : root.accentRed
                }

                ColumnLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 2
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: "CPU"
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 8
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.cpuPct + "%"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 9
                        font.bold: true
                    }
                }

                Item { Layout.fillHeight: true }

                ColumnLayout {
                    Layout.alignment: Qt.AlignHCenter
                    spacing: 4
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: root.fuel.available ? ((root.fuel.percent ?? 0) + "%") : "AC"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 9
                        font.bold: true
                    }
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: (root.fuel.rank || "A").charAt(0).toUpperCase()
                        color: root.fuel.color || root.accentYellow
                        font.family: root.smileFont
                        font.pixelSize: 18
                        font.bold: true
                    }
                }

                Rectangle {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 20
                    implicitWidth: 24
                    implicitHeight: 20
                    color: root.bgSurface
                    border.color: root.fgPrimary
                    border.width: 1
                    Text {
                        anchors.centerIn: parent
                        text: root.modeGlyph(root.activeMode)
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 9
                        font.bold: true
                    }
                }
            }
        }

        ColumnLayout {
            visible: !root.isCollapsed
            anchors.fill: parent
            anchors.leftMargin: 15
            anchors.rightMargin: 14
            anchors.topMargin: 12
            anchors.bottomMargin: 12
            spacing: 12

            // SECTION 1: SYSTEM / 60s
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        text: "SYSTEM / 60s"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 15
                        font.bold: true
                        font.letterSpacing: 1.0
                    }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        Layout.preferredWidth: 6
                        Layout.preferredHeight: 6
                        implicitWidth: 6
                        implicitHeight: 6
                        color: root.online ? root.fgPrimary : root.accentRed
                    }
                    Item {
                        Layout.preferredWidth: 32
                        Layout.preferredHeight: 22
                    }
                }

                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                // Static metric rows (zero widget recreation -> zero flicker)
                MetricRow {
                    metricLabel: "CPU"
                    metricValue: root.cpuPct + "%"
                    metricPoints: root.hist.cpu || []
                    minVal: 0
                    maxVal: 100
                    metricColor: root.fgPrimary
                }
                MetricRow {
                    metricLabel: "RAM"
                    metricValue: root.ramPct + "%"
                    metricPoints: root.hist.ram || []
                    minVal: 0
                    maxVal: 100
                    metricColor: root.ramPct >= 92 ? root.accentYellow : root.fgPrimary
                }
                MetricRow {
                    metricLabel: "GPU"
                    metricValue: root.hasGpu ? (root.gpuPct + "%") : "N/A"
                    metricPoints: root.hist.gpu || []
                    minVal: 0
                    maxVal: 100
                    metricColor: root.fgPrimary
                }
                MetricRow {
                    metricLabel: "TEMP"
                    metricValue: root.hasTemp ? (root.tempC + "°C") : "N/A"
                    metricPoints: root.hist.temp || []
                    minVal: 25
                    maxVal: 100
                    metricColor: (root.hasTemp && root.tempC >= 93) ? root.accentRed : ((root.hasTemp && root.tempC >= 85) ? root.accentYellow : root.fgPrimary)
                }
            }

            // SECTION 2: NETWORK
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                Text {
                    text: "NETWORK"
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 15
                    font.bold: true
                    font.letterSpacing: 1.0
                }
                Rectangle { Layout.fillWidth: true; Layout.preferredHeight: 1; color: root.borderSubtle }

                Text {
                    text: "↓  " + (root.net.rx_text || "0 B/s")
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 13
                }
                Text {
                    text: "↑  " + (root.net.tx_text || "0 B/s")
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 13
                }
                Text {
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: (root.vpn.label || "VPN OFF") + (root.net.wifi_ssid ? ("  //  " + root.net.wifi_ssid) : "")
                    color: root.vpnDropped ? root.accentOrange : ((root.vpn.state === "connected") ? root.fgPrimary : root.fgMuted)
                    font.family: root.smileFont
                    font.pixelSize: 10
                }
            }

            // SECTION 3: FUEL RANK
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "FUEL RANK"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 15
                        font.bold: true
                        font.letterSpacing: 1.0
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.fuel.available ? ((root.fuel.percent ?? 0) + "%") : "AC"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 14
                        font.bold: true
                    }
                }

                // Giant ULTRAKILL rank label
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: root.fuel.rank || "AC DIRECT"
                    color: root.fuel.color || root.accentYellow
                    font.family: root.smileFont
                    font.pixelSize: root.fuelRankPixelSize(root.fuel.rank || "AC DIRECT")
                    font.bold: true
                    font.letterSpacing: 1.0
                    elide: Text.ElideRight
                }

                // Crisp 1px bordered fuel bar
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 16
                    color: root.bgBase
                    border.color: root.fgPrimary
                    border.width: 1

                    Rectangle {
                        anchors.left: parent.left
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        anchors.margins: 2
                        width: Math.max(2, Math.round((parent.width - 4) * (root.fuel.available ? Math.min(100, Math.max(0, root.fuel.percent || 0)) : 100) / 100))
                        color: root.fuel.color || root.fgPrimary
                    }
                }

                // Power draw & ETA
                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "POWER DRAW"
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 11
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: (root.fuel.power_draw_w !== undefined && root.fuel.power_draw_w !== null) ? (Number(root.fuel.power_draw_w).toFixed(1) + " W") : "N/A"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 12
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "TIME LEFT"
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 11
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.fuel.time_remaining_text || "N/A"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 12
                    }
                }

                // Yellow BATTERY HEALTH badge (matching Reference 2 & 3)
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 22
                    color: root.batHealth >= 0 && root.batHealth < 60 ? root.accentOrange : root.accentYellow
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        Text {
                            text: "BATTERY HEALTH"
                            color: "#000000"
                            font.family: root.smileFont
                            font.pixelSize: 11
                            font.bold: true
                        }
                        Item { Layout.fillWidth: true }
                        Text {
                            text: root.batHealth >= 0 ? (root.batHealth + "%") : "N/A"
                            color: "#000000"
                            font.family: root.smileFont
                            font.pixelSize: 12
                            font.bold: true
                        }
                    }
                }
            }

            // SECTION 3.5: V1 // SYS LOG
            ColumnLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: 110
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6

                    Rectangle {
                        Layout.preferredWidth: 6
                        Layout.preferredHeight: 6
                        implicitWidth: 6
                        implicitHeight: 6
                        color: root.logPaused ? root.accentYellow : root.accentRed
                    }

                    Text {
                        text: "V1 // SYS LOG"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 12
                        font.bold: true
                        font.letterSpacing: 1.0
                    }

                    Item { Layout.fillWidth: true }

                    Rectangle {
                        Layout.preferredWidth: 44
                        Layout.preferredHeight: 16
                        implicitWidth: 44
                        implicitHeight: 16
                        color: holdMouse.containsMouse ? "#1C1C1C" : root.bgSurface
                        border.color: root.logPaused ? root.accentYellow : root.accentRed
                        border.width: 1

                        Text {
                            anchors.centerIn: parent
                            text: root.logPaused ? "HOLD" : "LIVE"
                            color: root.logPaused ? root.accentYellow : root.accentRed
                            font.family: root.smileFont
                            font.pixelSize: 9
                            font.bold: true
                        }

                        MouseArea {
                            id: holdMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            acceptedButtons: Qt.LeftButton
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.logPaused = !root.logPaused
                                if (!root.logPaused && v1LogList.count > 0) {
                                    Qt.callLater(function() {
                                        v1LogList.positionViewAtEnd()
                                    })
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    color: "#040404"
                    border.color: root.borderSubtle
                    border.width: 1
                    clip: true

                    // Top-left decorative V1 corner accent
                    Rectangle {
                        z: 2
                        anchors.left: parent.left
                        anchors.top: parent.top
                        width: 8
                        height: 1
                        color: root.accentRed
                    }
                    Rectangle {
                        z: 2
                        anchors.left: parent.left
                        anchors.top: parent.top
                        width: 1
                        height: 8
                        color: root.accentRed
                    }

                    ColumnLayout {
                        anchors.fill: parent
                        spacing: 0

                        ListView {
                            id: v1LogList
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            spacing: 4
                            topMargin: 6
                            bottomMargin: 6
                            leftMargin: 6
                            rightMargin: 6
                            model: v1LogModel

                            delegate: Rectangle {
                                width: Math.max(0, v1LogList.width - 12)
                                implicitHeight: logLineText.implicitHeight + 4
                                height: implicitHeight
                                color: model.sev === "CRIT" ? "#1B0407" : (model.sev === "WARN" ? "#161200" : "transparent")

                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: 2
                                    color: model.sev === "CRIT" ? root.accentRed : (model.sev === "WARN" ? root.accentYellow : "transparent")
                                }

                                Text {
                                    id: logLineText
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.leftMargin: model.sev === "OK" ? 0 : 5
                                    anchors.verticalCenter: parent.verticalCenter
                                    textFormat: Text.StyledText
                                    wrapMode: Text.Wrap
                                    lineHeight: 1.15
                                    font.family: root.smileFont
                                    font.pixelSize: 9
                                    text: "<font color='#6F6F6F'>" + model.ts + "</font> <font color='" + model.tagColor + "'>[" + model.tag + "]</font> <font color='" + model.msgColor + "'>" + root.escHtml(model.msg) + "</font>"
                                }
                            }

                            Text {
                                visible: v1LogModel.count === 0
                                anchors.centerIn: parent
                                text: "AWAITING V1 STREAM..."
                                color: "#6F6F6F"
                                font.family: root.smileFont
                                font.pixelSize: 9
                            }
                        }

                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 16
                            implicitHeight: 16
                            color: "#090909"

                            Rectangle {
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.top: parent.top
                                height: 1
                                color: "#1E1E1E"
                            }

                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: 6
                                anchors.rightMargin: 6

                                Text {
                                    text: "> JOURNALD // V1.OS"
                                    color: "#6F6F6F"
                                    font.family: root.smileFont
                                    font.pixelSize: 8
                                }

                                Item { Layout.fillWidth: true }

                                Text {
                                    text: v1LogModel.count + " EV"
                                    color: "#888888"
                                    font.family: root.smileFont
                                    font.pixelSize: 8
                                }
                            }
                        }
                    }
                }
            }

            // SECTION 4: POWER PROFILE
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                Text {
                    text: "POWER PROFILE"
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 15
                    font.bold: true
                    font.letterSpacing: 1.0
                }

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: profCol.implicitHeight + 2
                    color: root.bgBase
                    border.color: root.fgPrimary
                    border.width: 1

                    ColumnLayout {
                        id: profCol
                        anchors.fill: parent
                        anchors.margins: 1
                        spacing: 0

                        Repeater {
                            model: [
                                { id: "survival",  label: "SURVIVAL",  glyph: "S" },
                                { id: "standard",  label: "STANDARD",  glyph: "I" },
                                { id: "overdrive", label: "OVERDRIVE", glyph: "II" },
                                { id: "auto",      label: "AUTO",      glyph: "A" }
                            ]
                            delegate: Rectangle {
                                required property var modelData
                                required property int index
                                readonly property bool isActive: root.activeMode === modelData.id

                                Layout.fillWidth: true
                                Layout.preferredHeight: 34
                                color: isActive ? root.fgPrimary : (pArea.containsMouse ? "#1A1A1A" : root.bgBase)

                                Rectangle {
                                    visible: index > 0
                                    anchors.top: parent.top
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    height: 1
                                    color: root.borderSubtle
                                }

                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: 10
                                    anchors.rightMargin: 10
                                    spacing: 10

                                    Rectangle {
                                        Layout.preferredWidth: 22
                                        Layout.preferredHeight: 20
                                        color: "transparent"
                                        border.color: isActive ? "#000000" : root.fgMuted
                                        border.width: 1
                                        Text {
                                            anchors.centerIn: parent
                                            text: modelData.glyph
                                            color: isActive ? "#000000" : root.fgPrimary
                                            font.family: root.smileFont
                                            font.pixelSize: 10
                                            font.bold: true
                                        }
                                    }

                                    Text {
                                        text: modelData.label
                                        color: isActive ? "#000000" : root.fgPrimary
                                        font.family: root.smileFont
                                        font.pixelSize: 14
                                        font.bold: isActive
                                        font.letterSpacing: 1.0
                                    }

                                    Item { Layout.fillWidth: true }

                                    Text {
                                        visible: isActive
                                        text: "✓"
                                        color: "#000000"
                                        font.family: root.smileFont
                                        font.pixelSize: 15
                                        font.bold: true
                                    }
                                }

                                MouseArea {
                                    id: pArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.setPowerMode(modelData.id)
                                }
                            }
                        }
                    }
                }

                // Active AUTO rule status + inspect toggle
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.activeMode === "auto"
                    spacing: 6

                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: "RULE: " + ((root.power.auto && root.power.auto.matched_rule_name) ? root.power.auto.matched_rule_name : "Evaluating...")
                        color: root.accentYellow
                        font.family: root.smileFont
                        font.pixelSize: 10
                    }

                    Rectangle {
                        Layout.preferredWidth: rulesBtnTxt.implicitWidth + 10
                        Layout.preferredHeight: 18
                        color: root.rulesPopupOpen ? root.fgPrimary : root.bgSurface
                        border.color: root.fgPrimary
                        border.width: 1
                        Text {
                            id: rulesBtnTxt
                            anchors.centerIn: parent
                            text: root.rulesPopupOpen ? "HIDE" : "RULES"
                            color: root.rulesPopupOpen ? "#000000" : root.fgPrimary
                            font.family: root.smileFont
                            font.pixelSize: 9
                            font.bold: true
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.rulesPopupOpen = !root.rulesPopupOpen
                                if (root.rulesPopupOpen) root.fetchRules()
                            }
                        }
                    }
                }

                // Inline AUTO rules preview box
                Rectangle {
                    visible: root.activeMode === "auto" && root.rulesPopupOpen
                    Layout.fillWidth: true
                    implicitHeight: rulesCol.implicitHeight + 10
                    color: root.bgSurface
                    border.color: root.borderSubtle
                    border.width: 1

                    ColumnLayout {
                        id: rulesCol
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.top: parent.top
                        anchors.margins: 5
                        spacing: 3

                        Repeater {
                            model: root.rulesList
                            delegate: RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: (modelData.enabled ? "[ON] " : "[--] ") + (modelData.name || modelData.id)
                                    color: modelData.enabled ? root.fgPrimary : root.fgMuted
                                    font.family: root.smileFont
                                    font.pixelSize: 9
                                }
                                Text {
                                    text: (modelData.profile || "").toUpperCase()
                                    color: root.accentYellow
                                    font.family: root.smileFont
                                    font.pixelSize: 9
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
