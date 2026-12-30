import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as Plasma5Support

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Layout.minimumWidth: 244
    Layout.preferredWidth: 264
    Layout.fillHeight: true
    implicitWidth: 264
    implicitHeight: 900

    readonly property string apiBase: (Plasmoid.configuration && Plasmoid.configuration.apiBase) ? Plasmoid.configuration.apiBase : "http://127.0.0.1:17421"
    readonly property string ctlBin: (Plasmoid.configuration && Plasmoid.configuration.ctlBin) ? Plasmoid.configuration.ctlBin : "__SMILEOS_CTL_BIN__"
    readonly property string termBin: (Plasmoid.configuration && Plasmoid.configuration.termBin) ? Plasmoid.configuration.termBin : "__SMILEOS_TERM_BIN__"
    readonly property string smileFont: "VCR OSD Mono"

    readonly property color bgBase: "#000000"
    readonly property color bgSurface: "#050505"
    readonly property color fgPrimary: "#FFFFFF"
    readonly property color fgMuted: "#9A9A9A"
    readonly property color borderSubtle: "#2E2E2E"
    readonly property color accentRed: "#FF001E"
    readonly property color accentCrimson: "#E60019"
    readonly property color accentYellow: "#FFD600"

    property var snap: ({})
    property bool online: false
    property bool reqInFlight: false

    // Collapsible V1 Shell state
    property bool termExpanded: false
    property bool termBusy: false
    property string termCwdShort: "~"
    property var cmdHistory: []
    property int historyPos: -1
    readonly property int maxTermLines: 60

    // Periodic ULTRAKILL STATUS UPDATE typewriter state
    readonly property var txSegments: [
        { text: "STATUS UPDATE:",     beat: 9 },
        { text: "MACHINE ID:",        beat: 5 },
        { text: "V1",                 beat: 8 },
        { text: "LOCATION:",          beat: 5 },
        { text: "APPROACHING HELL",   beat: 8 },
        { text: "CURRENT OBJECTIVE:", beat: 5 },
        { text: "FIND A WEAPON",      beat: 14 },
        { text: "MANKIND IS DEAD.",   beat: 12 },
        { text: "BLOOD IS FUEL.",     beat: 12 },
        { text: "HELL IS FULL.",      beat: 0 }
    ]
    property string txPhase: "standby"
    property bool txVisible: false
    property int txStep: 0
    property var txOut: ["", "", "", "", "", "", "", "", "", ""]
    property int txActiveSeg: -1

    function emptyTxOut() {
        return ["", "", "", "", "", "", "", "", "", ""]
    }

    function startTransmission() {
        txPhaseTimer.stop()
        root.txOut = root.emptyTxOut()
        root.txStep = 0
        root.txActiveSeg = 0
        root.txPhase = "typing"
        root.txVisible = true
        txTypeTimer.restart()
    }

    function advanceTransmissionType() {
        root.txStep += 1
        var rem = root.txStep
        var segs = root.txSegments
        var next = root.emptyTxOut()
        var active = -1

        for (var i = 0; i < segs.length; i++) {
            var segText = segs[i].text
            var segLen = segText.length
            var segBeat = segs[i].beat
            if (rem <= segLen) {
                next[i] = segText.slice(0, rem)
                active = i
                break
            }
            next[i] = segText
            rem -= segLen
            if (rem < segBeat) {
                active = i
                break
            }
            rem -= segBeat
        }

        root.txOut = next
        root.txActiveSeg = active

        if (active === -1) {
            txTypeTimer.stop()
            root.txPhase = "holding"
            txPhaseTimer.interval = 12000
            txPhaseTimer.restart()
        }
    }

    function onTxPhaseTimeout() {
        if (root.txPhase === "holding") {
            root.txPhase = "fading"
            root.txVisible = false
            txPhaseTimer.interval = 800
            txPhaseTimer.restart()
        } else if (root.txPhase === "fading") {
            root.txOut = root.emptyTxOut()
            root.txActiveSeg = -1
            root.txPhase = "standby"
            txPhaseTimer.interval = 25000 + Math.floor(Math.random() * 15000)
            txPhaseTimer.restart()
        } else {
            if (!root.isSleeping && !root.termExpanded) {
                root.startTransmission()
            } else {
                txPhaseTimer.interval = 10000
                txPhaseTimer.restart()
            }
        }
    }

    onTermExpandedChanged: {
        if (root.termExpanded) {
            txTypeTimer.stop()
        } else if (root.txPhase === "typing" && !root.isSleeping) {
            txTypeTimer.restart()
        }
    }

    Timer {
        id: txTypeTimer
        interval: 70
        repeat: true
        running: false
        onTriggered: root.advanceTransmissionType()
    }

    Timer {
        id: txPhaseTimer
        interval: 1200
        repeat: false
        running: true
        onTriggered: root.onTxPhaseTimeout()
    }

    ListModel { id: termLines }

    function encodeUtf8Base64(str) {
        var utf8 = unescape(encodeURIComponent(str || ""))
        var chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        var out = ""
        for (var i = 0; i < utf8.length; i += 3) {
            var a = utf8.charCodeAt(i)
            var b = (i + 1 < utf8.length) ? utf8.charCodeAt(i + 1) : -1
            var c = (i + 2 < utf8.length) ? utf8.charCodeAt(i + 2) : -1
            var n = (a << 16) | ((b >= 0 ? b : 0) << 8) | (c >= 0 ? c : 0)
            out += chars.charAt((n >> 18) & 63)
            out += chars.charAt((n >> 12) & 63)
            out += (b >= 0) ? chars.charAt((n >> 6) & 63) : "="
            out += (c >= 0) ? chars.charAt(n & 63) : "="
        }
        return out
    }

    function appendTermLine(text, colorHex) {
        if (text === undefined || text === null) return
        var raw = String(text).replace(/\r\n/g, "\n").replace(/\n+$/, "")
        if (!raw) return
        var parts = raw.split("\n")
        for (var i = 0; i < parts.length; i++) {
            termLines.append({ lineText: parts[i], lineColor: colorHex })
        }
        while (termLines.count > root.maxTermLines) {
            termLines.remove(0, termLines.count - root.maxTermLines)
        }
        Qt.callLater(function() {
            if (termOutputList.count > 0) {
                termOutputList.positionViewAtEnd()
            }
        })
    }

    function submitTermCmd(rawCmd) {
        var cmd = (rawCmd || "").trim()
        if (!cmd || root.termBusy) return
        root.termExpanded = true
        root.cmdHistory.push(cmd)
        if (root.cmdHistory.length > 50) {
            root.cmdHistory = root.cmdHistory.slice(root.cmdHistory.length - 50)
        }
        root.historyPos = -1
        root.appendTermLine(root.termCwdShort + " $ " + cmd, "#FFD600")
        root.termBusy = true
        var b64 = root.encodeUtf8Base64(cmd)
        termExec.connectSource("python3 " + root.termBin + " " + b64)
        Qt.callLater(function() {
            if (root.termExpanded) termInputExpanded.forceActiveFocus()
        })
    }

    function historyPrev(field) {
        if (root.cmdHistory.length === 0) return
        if (root.historyPos === -1) root.historyPos = root.cmdHistory.length - 1
        else if (root.historyPos > 0) root.historyPos -= 1
        field.text = root.cmdHistory[root.historyPos]
        field.cursorPosition = field.text.length
    }

    function historyNext(field) {
        if (root.cmdHistory.length === 0 || root.historyPos === -1) return
        if (root.historyPos < root.cmdHistory.length - 1) {
            root.historyPos += 1
            field.text = root.cmdHistory[root.historyPos]
            field.cursorPosition = field.text.length
        } else {
            root.historyPos = -1
            field.text = ""
        }
    }

    Plasma5Support.DataSource {
        id: termExec
        engine: "executable"
        connectedSources: []
        onNewData: function(sourceName, data) {
            disconnectSource(sourceName)
            if (sourceName.indexOf("smile_ctl.py") !== -1) {
                return
            }
            root.termBusy = false
            var stdout = (data && data.stdout) ? String(data.stdout).trim() : ""
            var stderr = (data && data.stderr) ? String(data.stderr).trim() : ""
            if (stdout) {
                try {
                    var res = JSON.parse(stdout)
                    if (res.short_cwd) root.termCwdShort = String(res.short_cwd)
                    if (res.cleared) {
                        termLines.clear()
                    } else {
                        if (res.stdout) root.appendTermLine(res.stdout, res.launched ? "#38BDF8" : "#FFFFFF")
                        if (res.stderr) root.appendTermLine(res.stderr, "#FF3344")
                    }
                    Qt.callLater(function() {
                        if (root.termExpanded) termInputExpanded.forceActiveFocus()
                    })
                    return
                } catch (e) {
                    root.appendTermLine(stdout, "#FFFFFF")
                }
            }
            if (stderr) root.appendTermLine(stderr, "#FF3344")
        }
    }

    readonly property bool isSleeping: !!(root.snap.idle && (root.snap.idle.idle || root.snap.idle.screen_locked))
    onIsSleepingChanged: {
        if (root.isSleeping) {
            txTypeTimer.stop()
            txPhaseTimer.stop()
        } else {
            if (root.txPhase === "typing" && !root.termExpanded) {
                txTypeTimer.restart()
            } else {
                txPhaseTimer.interval = (root.txPhase === "standby") ? 5000 : 1000
                txPhaseTimer.restart()
            }
        }
    }
    readonly property bool onBattery: !!(root.snap.fuel && root.snap.fuel.on_battery)

    function pollIntervalMs() {
        if (root.isSleeping) return 8000
        if (root.onBattery) return 2500
        return 1500
    }

    function statusColor(st) {
        if (st === "CRIT") return root.accentRed
        if (st === "WARN") return root.accentYellow
        return root.fgPrimary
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
                } catch (e) {
                    root.online = false
                }
            } else {
                root.online = false
            }
        }
        xhr.send()
    }

    Timer {
        interval: root.pollIntervalMs()
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.fetchTelemetry()
    }

    readonly property var integ: root.snap.integrity || ({})
    readonly property var dmg: root.snap.damage_report || ({})
    readonly property var summary: integ.summary || ({ "thermals": "OK", "storage": "OK", "services": "OK" })
    readonly property var clk: root.snap.clock || ({})

    Rectangle {
        anchors.fill: parent
        color: root.bgBase

        // Right 1px white border separator
        Rectangle {
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: 1
            color: root.fgPrimary
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.leftMargin: 14
            anchors.rightMargin: 15
            anchors.topMargin: 14
            anchors.bottomMargin: 14
            spacing: 12

            // Title
            Text {
                Layout.fillWidth: true
                text: "SYSTEM INTEGRITY"
                color: root.fgPrimary
                font.family: root.smileFont
                font.pixelSize: 18
                font.bold: true
                font.letterSpacing: 1.0
                elide: Text.ElideRight
            }

            // Rank readout: P | PERFECT
            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Text {
                    text: root.integ.rank || "P"
                    color: root.integ.color || root.accentYellow
                    font.family: root.smileFont
                    font.pixelSize: 56
                    font.bold: true
                }

                Rectangle {
                    width: 2
                    Layout.preferredHeight: 42
                    color: root.fgPrimary
                }

                Text {
                    Layout.fillWidth: true
                    text: root.integ.label || (root.online ? "PERFECT" : "OFFLINE")
                    color: root.online ? root.fgPrimary : root.accentRed
                    font.family: root.smileFont
                    font.pixelSize: 28
                    font.bold: true
                    font.letterSpacing: 1.2
                    elide: Text.ElideRight
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }

            // Fixed-height ULTRAKILL STATUS UPDATE typewriter slot (zero layout shift on V1)
            Item {
                id: txSlot
                Layout.fillWidth: true
                Layout.preferredHeight: root.termExpanded ? 0 : 138
                visible: !root.termExpanded
                clip: true

                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.startTransmission()
                }

                ColumnLayout {
                    anchors.fill: parent
                    anchors.topMargin: 2
                    spacing: 2
                    opacity: root.txVisible ? 1.0 : 0.0

                    Behavior on opacity {
                        NumberAnimation { duration: 650; easing.type: Easing.InOutQuad }
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.txOut[0] + (root.txActiveSeg === 0 ? "█" : "")
                        color: "#B0B0B0"
                        font.family: root.smileFont
                        font.pixelSize: 11
                        elide: Text.ElideRight
                    }

                    Item { Layout.fillWidth: true; Layout.preferredHeight: 4 }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.preferredWidth: 118
                            text: root.txOut[1] + (root.txActiveSeg === 1 ? "█" : "")
                            color: "#9A9A9A"
                            font.family: root.smileFont
                            font.pixelSize: 10
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.txOut[2] + (root.txActiveSeg === 2 ? "█" : "")
                            color: "#C8C8C8"
                            font.family: root.smileFont
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.preferredWidth: 118
                            text: root.txOut[3] + (root.txActiveSeg === 3 ? "█" : "")
                            color: "#9A9A9A"
                            font.family: root.smileFont
                            font.pixelSize: 10
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.txOut[4] + (root.txActiveSeg === 4 ? "█" : "")
                            color: "#C8C8C8"
                            font.family: root.smileFont
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.preferredWidth: 118
                            text: root.txOut[5] + (root.txActiveSeg === 5 ? "█" : "")
                            color: "#9A9A9A"
                            font.family: root.smileFont
                            font.pixelSize: 10
                        }
                        Text {
                            Layout.fillWidth: true
                            text: root.txOut[6] + (root.txActiveSeg === 6 ? "█" : "")
                            color: "#C8C8C8"
                            font.family: root.smileFont
                            font.pixelSize: 10
                            elide: Text.ElideRight
                        }
                    }

                    Item { Layout.fillWidth: true; Layout.preferredHeight: 6 }

                    Text {
                        Layout.fillWidth: true
                        text: root.txOut[7] + (root.txActiveSeg === 7 ? "█" : "")
                        color: root.accentRed
                        font.family: root.smileFont
                        font.pixelSize: 13
                        font.bold: true
                        font.letterSpacing: 0.6
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.txOut[8] + (root.txActiveSeg === 8 ? "█" : "")
                        color: root.accentRed
                        font.family: root.smileFont
                        font.pixelSize: 13
                        font.bold: true
                        font.letterSpacing: 0.6
                        elide: Text.ElideRight
                    }

                    Text {
                        Layout.fillWidth: true
                        text: root.txOut[9] + (root.txActiveSeg === 9 ? "█" : "")
                        color: root.accentRed
                        font.family: root.smileFont
                        font.pixelSize: 13
                        font.bold: true
                        font.letterSpacing: 0.6
                        elide: Text.ElideRight
                    }

                    Item { Layout.fillHeight: true }
                }
            }

            // Layered V1 Schematic with live damage overlays
            Item {
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.minimumHeight: root.termExpanded ? 170 : 260

                V1Schematic {
                    anchors.centerIn: parent
                    width: Math.min(parent.width, parent.height * (240 / 288))
                    height: width * (288 / 240)
                    zones: root.dmg.zones || ({})
                }
            }

            // Collapsible SmileOS V1 Command Bar (30px single line collapsed, 230px expanded)
            Rectangle {
                id: termBox
                Layout.fillWidth: true
                Layout.preferredHeight: root.termExpanded ? 230 : 30
                color: root.termExpanded ? root.bgSurface : root.bgBase
                border.color: (termInputCollapsed.activeFocus || termInputExpanded.activeFocus) ? root.accentCrimson : (termHover.hovered ? root.fgPrimary : root.borderSubtle)
                border.width: 1
                clip: true

                Behavior on Layout.preferredHeight {
                    NumberAnimation { duration: 120; easing.type: Easing.OutCubic }
                }

                HoverHandler { id: termHover }

                // Collapsed state: single crisp 30px command line
                RowLayout {
                    visible: !root.termExpanded
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 6
                    spacing: 6

                    Text {
                        text: ">_"
                        color: root.accentCrimson
                        font.family: root.smileFont
                        font.pixelSize: 11
                        font.bold: true
                    }

                    QQC2.TextField {
                        id: termInputCollapsed
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        placeholderText: "v1@smileos:~$"
                        placeholderTextColor: root.fgMuted
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 11
                        background: Item {}
                        leftPadding: 0
                        rightPadding: 0
                        topPadding: 0
                        bottomPadding: 0
                        onAccepted: {
                            var cmd = text
                            text = ""
                            root.submitTermCmd(cmd)
                        }
                        Keys.onUpPressed: root.historyPrev(termInputCollapsed)
                        Keys.onDownPressed: root.historyNext(termInputCollapsed)
                    }

                    Rectangle {
                        width: 20
                        height: 18
                        color: expBtnArea.containsMouse ? root.fgPrimary : root.bgBase
                        border.color: root.borderSubtle
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: "+"
                            color: expBtnArea.containsMouse ? "#000000" : root.fgPrimary
                            font.family: root.smileFont
                            font.pixelSize: 11
                            font.bold: true
                        }
                        MouseArea {
                            id: expBtnArea
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                root.termExpanded = true
                                Qt.callLater(function() { termInputExpanded.forceActiveFocus() })
                            }
                        }
                    }
                }

                // Expanded state: 230px V1 shell console
                ColumnLayout {
                    visible: root.termExpanded
                    anchors.fill: parent
                    spacing: 0

                    // Header strip
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 24
                        color: "#0D0D0D"

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 4
                            spacing: 5

                            Text {
                                text: ">_ V1 SHELL"
                                color: root.accentCrimson
                                font.family: root.smileFont
                                font.pixelSize: 10
                                font.bold: true
                            }
                            Text {
                                Layout.fillWidth: true
                                text: root.termCwdShort
                                color: root.fgMuted
                                font.family: root.smileFont
                                font.pixelSize: 9
                                elide: Text.ElideLeft
                            }

                            // Open full Konsole in SmileOS profile
                            Rectangle {
                                width: 20
                                height: 16
                                color: fullTermArea.containsMouse ? root.fgPrimary : root.bgBase
                                border.color: root.borderSubtle
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "↗"
                                    color: fullTermArea.containsMouse ? "#000000" : root.fgPrimary
                                    font.family: root.smileFont
                                    font.pixelSize: 9
                                }
                                MouseArea {
                                    id: fullTermArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: termExec.connectSource("python3 " + root.ctlBin + " launch konsole")
                                }
                            }

                            // Clear output
                            Rectangle {
                                width: 28
                                height: 16
                                color: clrArea.containsMouse ? root.fgPrimary : root.bgBase
                                border.color: root.borderSubtle
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "CLR"
                                    color: clrArea.containsMouse ? "#000000" : root.fgMuted
                                    font.family: root.smileFont
                                    font.pixelSize: 8
                                    font.bold: true
                                }
                                MouseArea {
                                    id: clrArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: termLines.clear()
                                }
                            }

                            // Collapse back to single 30px line
                            Rectangle {
                                width: 20
                                height: 16
                                color: colArea.containsMouse ? root.fgPrimary : root.bgBase
                                border.color: root.borderSubtle
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: "-"
                                    color: colArea.containsMouse ? "#000000" : root.fgPrimary
                                    font.family: root.smileFont
                                    font.pixelSize: 11
                                    font.bold: true
                                }
                                MouseArea {
                                    id: colArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.termExpanded = false
                                }
                            }
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }

                    // Output feed
                    ListView {
                        id: termOutputList
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.leftMargin: 6
                        Layout.rightMargin: 6
                        Layout.topMargin: 4
                        Layout.bottomMargin: 4
                        clip: true
                        spacing: 1
                        model: termLines

                        delegate: Text {
                            required property string lineText
                            required property string lineColor
                            width: termOutputList.width
                            text: lineText
                            color: lineColor
                            font.family: root.smileFont
                            font.pixelSize: 10
                            wrapMode: Text.WrapAnywhere
                        }
                    }

                    Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }

                    // Interactive command input
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 26
                        color: root.bgBase

                        RowLayout {
                            anchors.fill: parent
                            anchors.leftMargin: 8
                            anchors.rightMargin: 8
                            spacing: 6

                            Text {
                                text: root.termBusy ? "..." : "$"
                                color: root.termBusy ? root.accentYellow : root.accentCrimson
                                font.family: root.smileFont
                                font.pixelSize: 11
                                font.bold: true
                            }

                            QQC2.TextField {
                                id: termInputExpanded
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                enabled: !root.termBusy
                                placeholderText: "command..."
                                placeholderTextColor: root.fgMuted
                                color: root.fgPrimary
                                font.family: root.smileFont
                                font.pixelSize: 11
                                background: Item {}
                                leftPadding: 0
                                rightPadding: 0
                                topPadding: 0
                                bottomPadding: 0
                                onAccepted: {
                                    var cmd = text
                                    text = ""
                                    root.submitTermCmd(cmd)
                                }
                                Keys.onUpPressed: root.historyPrev(termInputExpanded)
                                Keys.onDownPressed: root.historyNext(termInputExpanded)
                                Keys.onEscapePressed: root.termExpanded = false
                            }
                        }
                    }
                }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }

            // Subsystem status table (static rows -> zero flicker)
            component StatusRow: RowLayout {
                property string lbl: ""
                property string val: "OK"
                Layout.fillWidth: true
                Text {
                    text: parent.lbl
                    color: root.fgMuted
                    font.family: root.smileFont
                    font.pixelSize: 13
                    font.letterSpacing: 0.8
                }
                Item { Layout.fillWidth: true }
                Text {
                    text: parent.val
                    color: root.statusColor(parent.val)
                    font.family: root.smileFont
                    font.pixelSize: 14
                    font.bold: true
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                spacing: 6

                StatusRow { lbl: "THERMALS"; val: root.summary.thermals || "OK" }
                StatusRow { lbl: "STORAGE";  val: root.summary.storage  || "OK" }
                StatusRow { lbl: "SERVICES"; val: root.summary.services || "OK" }
            }

            Rectangle { Layout.fillWidth: true; height: 1; color: root.borderSubtle }

            // Laptop uptime & session duration (carried over from TomcatOS per user request)
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 4

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "UPTIME"
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 13
                        font.letterSpacing: 0.8
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.clk.uptime_text || "00:00:00"
                        color: root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 16
                        font.bold: true
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "SESSION"
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 10
                        font.letterSpacing: 0.8
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        text: root.clk.session_text || "00:00:00"
                        color: root.fgMuted
                        font.family: root.smileFont
                        font.pixelSize: 11
                    }
                }
            }
        }
    }
}
