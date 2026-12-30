import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Layout.fillWidth: true
    Layout.minimumHeight: 34
    Layout.preferredHeight: 34
    Layout.maximumHeight: 34

    readonly property string apiBase: (Plasmoid.configuration && Plasmoid.configuration.apiBase) ? Plasmoid.configuration.apiBase : "http://127.0.0.1:17421"
    readonly property string smileFont: "VCR OSD Mono"
    readonly property color bgBase: "#000000"
    readonly property color fgPrimary: "#FFFFFF"
    readonly property color fgMuted: "#9A9A9A"
    readonly property color accentRed: "#FF001E"
    readonly property color accentYellow: "#FFD600"

    property var snap: ({})
    property bool online: false
    property bool reqInFlight: false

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

    readonly property var sys: root.snap.system || ({})
    readonly property var temps: sys.temps || ({})
    readonly property var net: root.snap.net || ({})
    readonly property var fuel: root.snap.fuel || ({})
    readonly property int cpuVal: Math.round(sys.cpu_percent || 0)
    readonly property int ramVal: Math.round((sys.ram && sys.ram.percent !== undefined) ? sys.ram.percent : 0)
    readonly property bool hasTemp: temps.cpu !== undefined && temps.cpu !== null
    readonly property int tempVal: hasTemp ? Math.round(temps.cpu) : 0
    readonly property bool hasBat: !!fuel.available && fuel.percent !== undefined && fuel.percent !== null
    readonly property int batPct: hasBat ? Math.round(fuel.percent) : -1
    readonly property bool acOnline: !!fuel.ac_online

    Rectangle {
        anchors.fill: parent
        color: root.bgBase

        // Bottom 1px white structural divider
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: 1
            color: root.fgPrimary
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: 12
            anchors.rightMargin: 12
            spacing: 14

            // Brand: V1 | SmileOS (text only, no graphic logo)
            RowLayout {
                spacing: 10
                Text {
                    text: "V1"
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 16
                    font.bold: true
                    font.italic: true
                    font.letterSpacing: 1.0
                }
                Rectangle {
                    Layout.preferredWidth: 1
                    Layout.preferredHeight: 16
                    color: root.fgMuted
                }
                Text {
                    text: "SmileOS"
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 13
                    font.letterSpacing: 0.8
                }
            }

            // Live inline telemetry readout
            RowLayout {
                Layout.leftMargin: 18
                spacing: 16
                opacity: root.online ? 1.0 : 0.45

                Text {
                    text: "CPU " + root.cpuVal + "%"
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 12
                }
                Text {
                    text: "RAM " + root.ramVal + "%"
                    color: root.ramVal >= 92 ? root.accentYellow : root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 12
                }
                Text {
                    text: "TEMP " + (root.hasTemp ? (root.tempVal + "°C") : "N/A")
                    color: (root.hasTemp && root.tempVal >= 93) ? root.accentRed : ((root.hasTemp && root.tempVal >= 85) ? root.accentYellow : root.fgPrimary)
                    font.family: root.smileFont
                    font.pixelSize: 12
                }
                Text {
                    text: "↓" + (root.net.rx_text || "0 B/s")
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 12
                }
                Text {
                    text: "↑" + (root.net.tx_text || "0 B/s")
                    color: root.fgPrimary
                    font.family: root.smileFont
                    font.pixelSize: 12
                }

                // Compact battery readout + minimal geometric glyph
                RowLayout {
                    spacing: 6
                    visible: root.hasBat

                    Text {
                        text: root.batPct + "%"
                        color: (root.onBattery && root.batPct <= 15) ? root.accentRed : root.fgPrimary
                        font.family: root.smileFont
                        font.pixelSize: 12
                    }

                    Item {
                        Layout.preferredWidth: 24
                        Layout.preferredHeight: 12
                        implicitWidth: 24
                        implicitHeight: 12
                        Rectangle {
                            x: 0; y: 0; width: 21; height: 12
                            color: "transparent"
                            border.color: (root.onBattery && root.batPct <= 15) ? root.accentRed : root.fgPrimary
                            border.width: 1
                            Rectangle {
                                x: 2; y: 2
                                height: 8
                                width: Math.max(1, Math.round(17 * Math.min(100, Math.max(0, root.batPct)) / 100))
                                color: (root.onBattery && root.batPct <= 15) ? root.accentRed : root.fgPrimary
                            }
                        }
                        Rectangle {
                            x: 21; y: 3; width: 2; height: 6
                            color: (root.onBattery && root.batPct <= 15) ? root.accentRed : root.fgPrimary
                        }
                    }

                    Text {
                        visible: root.acOnline
                        text: "⚡"
                        color: root.accentYellow
                        font.family: root.smileFont
                        font.pixelSize: 11
                    }
                }

                Text {
                    visible: !root.online
                    text: "[DAEMON OFFLINE]"
                    color: root.accentRed
                    font.family: root.smileFont
                    font.pixelSize: 11
                }
            }

            // Flexible spacer so Plasma SystemTray + DigitalClock sit flush right
            Item { Layout.fillWidth: true }
        }
    }
}
