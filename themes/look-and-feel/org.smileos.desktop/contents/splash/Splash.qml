/*
    SPDX-License-Identifier: GPL-2.0-or-later
    SmileOS V1 — Boot Splash Sequence (KSplashQML, Plasma 6)
*/

import QtQuick
import org.kde.kirigami as Kirigami

Rectangle {
    id: root
    color: "#000000"

    property int stage: 0

    readonly property real uiScale: Math.max(0.7, Math.min(width / 1920, height / 1200))
    readonly property string monoFont: "VCR OSD Mono"
    readonly property color accentRed: "#E60019"
    readonly property color accentYellow: "#FFD000"
    readonly property color textPrimary: "#FFFFFF"
    readonly property color textMuted: "#7A7A7A"
    readonly property color lineBorder: "#2A2A2A"
    readonly property bool animationsEnabled: Kirigami.Units.longDuration > 1

    readonly property var txSegments: [
        { text: "SMILE OS",                  charMs: 18, pauseMs: 56 },
        { text: "MACHINE INTERFACE // V1",   charMs: 7,  pauseMs: 58 },
        { text: "CORE SYSTEMS ........",     charMs: 3,  pauseMs: 20 },
        { text: "ONLINE",                    charMs: 7,  pauseMs: 30 },
        { text: "OPTICAL MODULE ......",     charMs: 3,  pauseMs: 20 },
        { text: "ONLINE",                    charMs: 7,  pauseMs: 30 },
        { text: "MEMORY ..............",     charMs: 3,  pauseMs: 20 },
        { text: "ONLINE",                    charMs: 7,  pauseMs: 30 },
        { text: "POWER SUPPLY ........",     charMs: 3,  pauseMs: 20 },
        { text: "ONLINE",                    charMs: 7,  pauseMs: 62 },
        { text: "ALL SYSTEMS OPERATIONAL.",  charMs: 6,  pauseMs: 54 },
        { text: "YOU ARE ALIVE.",            charMs: 11, pauseMs: 68 },
        { text: "NOW SMILE.",                charMs: 13, pauseMs: 0 }
    ]

    readonly property int totalDurationMs: {
        var sum = 0;
        for (var i = 0; i < txSegments.length; i++) {
            sum += txSegments[i].text.length * txSegments[i].charMs + txSegments[i].pauseMs;
        }
        return sum;
    }

    property real elapsedMs: 0
    property int seenFrames: 0
    property bool txDone: !animationsEnabled
    property int txActiveSeg: animationsEnabled ? 0 : -1
    property var txOut: ["", "", "", "", "", "", "", "", "", "", "", "", ""]
    property bool cursorVisible: true

    readonly property real progress: {
        var typeProgress = totalDurationMs > 0 ? Math.min(elapsedMs / totalDurationMs, 1.0) : 1.0;
        var stageProgress = Math.min(Math.max(stage, 0) / 5.0, 1.0);
        return txDone ? 1.0 : Math.min(1.0, typeProgress * 0.88 + stageProgress * 0.12);
    }

    function emptyTxOut() {
        return ["", "", "", "", "", "", "", "", "", "", "", "", ""];
    }

    function completeAllText() {
        var full = [];
        for (var i = 0; i < txSegments.length; i++) {
            full.push(txSegments[i].text);
        }
        txOut = full;
        txActiveSeg = -1;
        elapsedMs = totalDurationMs;
        txDone = true;
    }

    function updateTypeFromElapsed(ms) {
        var rem = Math.max(0, ms);
        var segs = txSegments;
        var next = emptyTxOut();
        var active = -1;
        var finished = true;

        for (var i = 0; i < segs.length; i++) {
            var segText = segs[i].text;
            var charMs = segs[i].charMs;
            var pauseMs = segs[i].pauseMs;
            var typeDur = segText.length * charMs;

            if (rem < typeDur) {
                var count = Math.max(1, Math.min(segText.length, Math.floor(rem / charMs) + 1));
                next[i] = segText.slice(0, count);
                active = i;
                finished = false;
                break;
            }
            next[i] = segText;
            rem -= typeDur;
            if (rem < pauseMs) {
                active = i;
                finished = false;
                break;
            }
            rem -= pauseMs;
        }

        txOut = next;
        txActiveSeg = active;
        if (finished) {
            txDone = true;
            elapsedMs = totalDurationMs;
        }
    }

    Component.onCompleted: {
        if (!animationsEnabled) {
            completeAllText();
        }
    }

    FrameAnimation {
        id: typeAnim
        running: root.animationsEnabled && !root.txDone
        onTriggered: {
            if (root.seenFrames === 0) {
                root.seenFrames = 1;
                root.updateTypeFromElapsed(0);
                return;
            }
            root.seenFrames += 1;
            var dtMs = Math.min(Math.max(frameTime * 1000.0, 0.0), 60.0);
            root.elapsedMs += dtMs;
            root.updateTypeFromElapsed(root.elapsedMs);
        }
    }

    Timer {
        id: cursorTimer
        interval: 360
        repeat: true
        running: root.animationsEnabled && root.txDone
        onTriggered: root.cursorVisible = !root.cursorVisible
    }

    // Subtle technical engineering grid
    Canvas {
        id: gridCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        opacity: 0.45
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var step = Math.round(64 * root.uiScale);
            if (step < 16) {
                return;
            }
            ctx.strokeStyle = "#141414";
            ctx.lineWidth = 1;
            ctx.beginPath();
            for (var x = step; x < width; x += step) {
                ctx.moveTo(x + 0.5, 0);
                ctx.lineTo(x + 0.5, height);
            }
            for (var y = step; y < height; y += step) {
                ctx.moveTo(0, y + 0.5);
                ctx.lineTo(width, y + 0.5);
            }
            ctx.stroke();
        }
    }

    // Top crimson bar
    Rectangle {
        id: topBar
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        height: Math.max(2, Math.round(3 * root.uiScale))
        color: root.accentRed
    }

    // Top header strip
    Item {
        anchors.top: topBar.bottom
        anchors.topMargin: 18 * root.uiScale
        anchors.left: parent.left
        anchors.leftMargin: 36 * root.uiScale
        anchors.right: parent.right
        anchors.rightMargin: 36 * root.uiScale
        height: 28 * root.uiScale

        Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12 * root.uiScale

            Text {
                text: "V1"
                color: root.textPrimary
                font.family: root.monoFont
                font.pixelSize: 18 * root.uiScale
                font.weight: Font.Black
                font.italic: true
                font.letterSpacing: 1.5 * root.uiScale
                anchors.verticalCenter: parent.verticalCenter
            }

            Rectangle {
                width: 1
                height: 16 * root.uiScale
                color: root.textMuted
                anchors.verticalCenter: parent.verticalCenter
            }

            Text {
                text: "SmileOS"
                color: root.textPrimary
                font.family: root.monoFont
                font.pixelSize: 15 * root.uiScale
                font.letterSpacing: 2.0 * root.uiScale
                anchors.verticalCenter: parent.verticalCenter
            }
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "BOOT SEQUENCE // WAYLAND"
            color: root.textMuted
            font.family: root.monoFont
            font.pixelSize: 13 * root.uiScale
            font.letterSpacing: 1.8 * root.uiScale
        }
    }

    // Corner hairline brackets
    Canvas {
        id: frameCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Cooperative
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var m = Math.round(28 * root.uiScale);
            var b = Math.round(32 * root.uiScale);
            var t = 58 * root.uiScale;
            var bot = 52 * root.uiScale;

            ctx.strokeStyle = "#FFFFFF";
            ctx.globalAlpha = 0.42;
            ctx.lineWidth = 1.5;

            // Top-left
            ctx.beginPath();
            ctx.moveTo(m, t + b);
            ctx.lineTo(m, t);
            ctx.lineTo(m + b, t);
            // Top-right
            ctx.moveTo(width - m - b, t);
            ctx.lineTo(width - m, t);
            ctx.lineTo(width - m, t + b);
            // Bottom-left
            ctx.moveTo(m, height - bot - b);
            ctx.lineTo(m, height - bot);
            ctx.lineTo(m + b, height - bot);
            // Bottom-right
            ctx.moveTo(width - m - b, height - bot);
            ctx.lineTo(width - m, height - bot);
            ctx.lineTo(width - m, height - bot - b);
            ctx.stroke();
        }
    }

    // Center monochrome boot terminal block
    Rectangle {
        id: terminalBox
        anchors.centerIn: parent
        width: Math.min(parent.width - 120 * root.uiScale, 760 * root.uiScale)
        height: Math.max(548 * root.uiScale, terminalCol.implicitHeight + 104 * root.uiScale)
        color: "#060606"
        border.width: 1
        border.color: root.lineBorder

        // Left crimson vertical bar accent
        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: Math.max(2, Math.round(4 * root.uiScale))
            color: root.accentRed
        }

        Column {
            id: terminalCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: 56 * root.uiScale
            anchors.rightMargin: 48 * root.uiScale
            spacing: 14 * root.uiScale

            // Line 1: SMILE OS ///
            Row {
                height: 52 * root.uiScale
                spacing: 18 * root.uiScale

                Text {
                    text: root.txOut[0] + (root.txActiveSeg === 0 ? "█" : "")
                    color: root.textPrimary
                    font.family: root.monoFont
                    font.pixelSize: 44 * root.uiScale
                    font.weight: Font.Black
                    font.letterSpacing: 3.5 * root.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                }

                Row {
                    spacing: 6 * root.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: root.txOut[0].length >= 8 ? 1.0 : 0.0

                    Behavior on opacity {
                        enabled: root.animationsEnabled
                        NumberAnimation { duration: 70 }
                    }

                    Repeater {
                        model: 3
                        Rectangle {
                            width: 9 * root.uiScale
                            height: 30 * root.uiScale
                            color: root.accentRed
                            transform: Matrix4x4 {
                                matrix: Qt.matrix4x4(
                                    1, -0.32, 0, 0,
                                    0,  1,    0, 0,
                                    0,  0,    1, 0,
                                    0,  0,    0, 1
                                )
                            }
                        }
                    }
                }
            }

            // Line 2: MACHINE INTERFACE // V1
            Text {
                height: 26 * root.uiScale
                text: root.txOut[1] + (root.txActiveSeg === 1 ? "█" : "")
                color: root.accentRed
                font.family: root.monoFont
                font.pixelSize: 20 * root.uiScale
                font.weight: Font.Bold
                font.letterSpacing: 2.8 * root.uiScale
            }

            // Spacer + subtle hairline
            Item {
                width: parent.width
                height: 18 * root.uiScale

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: root.lineBorder
                }
            }

            // Lines 3..6: system check lines
            Repeater {
                model: [
                    { labelSeg: 2, valSeg: 3 },
                    { labelSeg: 4, valSeg: 5 },
                    { labelSeg: 6, valSeg: 7 },
                    { labelSeg: 8, valSeg: 9 }
                ]

                Row {
                    height: 28 * root.uiScale
                    spacing: 12 * root.uiScale

                    Text {
                        text: root.txOut[modelData.labelSeg] + (root.txActiveSeg === modelData.labelSeg ? "█" : "")
                        color: root.textMuted
                        font.family: root.monoFont
                        font.pixelSize: 22 * root.uiScale
                        font.letterSpacing: 1.6 * root.uiScale
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    Text {
                        text: root.txOut[modelData.valSeg] + (root.txActiveSeg === modelData.valSeg ? "█" : "")
                        color: root.textPrimary
                        font.family: root.monoFont
                        font.pixelSize: 22 * root.uiScale
                        font.weight: Font.Bold
                        font.letterSpacing: 2.0 * root.uiScale
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
            }

            // Spacer + subtle hairline
            Item {
                width: parent.width
                height: 18 * root.uiScale

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    height: 1
                    color: root.lineBorder
                }
            }

            // Line 7: ALL SYSTEMS OPERATIONAL.
            Text {
                height: 28 * root.uiScale
                text: root.txOut[10] + (root.txActiveSeg === 10 ? "█" : "")
                color: root.textPrimary
                font.family: root.monoFont
                font.pixelSize: 22 * root.uiScale
                font.letterSpacing: 2.0 * root.uiScale
            }

            // Line 8: YOU ARE ALIVE.
            Text {
                height: 30 * root.uiScale
                text: root.txOut[11] + (root.txActiveSeg === 11 ? "█" : "")
                color: root.accentYellow
                font.family: root.monoFont
                font.pixelSize: 24 * root.uiScale
                font.weight: Font.Bold
                font.letterSpacing: 2.4 * root.uiScale
            }

            // Line 9: NOW SMILE. █
            Row {
                height: 38 * root.uiScale
                spacing: 12 * root.uiScale

                Text {
                    text: root.txOut[12]
                    color: root.accentRed
                    font.family: root.monoFont
                    font.pixelSize: 30 * root.uiScale
                    font.weight: Font.Black
                    font.letterSpacing: 3.2 * root.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    visible: root.txOut[12].length > 0
                    width: 14 * root.uiScale
                    height: 24 * root.uiScale
                    color: root.accentRed
                    opacity: root.txActiveSeg === 12 ? 1.0 : (root.cursorVisible ? 1.0 : 0.15)
                    anchors.verticalCenter: parent.verticalCenter

                    Behavior on opacity {
                        enabled: root.animationsEnabled
                        NumberAnimation { duration: 80 }
                    }
                }
            }
        }
    }

    // Footer + progress bar
    Item {
        id: footer
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 18 * root.uiScale
        anchors.left: parent.left
        anchors.leftMargin: 36 * root.uiScale
        anchors.right: parent.right
        anchors.rightMargin: 36 * root.uiScale
        height: 22 * root.uiScale

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: "FEDORA KDE PLASMA 6  //  SMILE OS 0.1.0-ALPHA"
            color: root.textMuted
            font.family: root.monoFont
            font.pixelSize: 12 * root.uiScale
            font.letterSpacing: 1.6 * root.uiScale
        }

        Text {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "STAGE 0" + Math.min(Math.max(root.stage, 0), 5) + " / 05"
            color: root.textMuted
            font.family: root.monoFont
            font.pixelSize: 12 * root.uiScale
            font.letterSpacing: 1.6 * root.uiScale
        }
    }

    Rectangle {
        id: progressTrack
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        height: Math.max(2, Math.round(3 * root.uiScale))
        color: "#1A1A1A"

        Rectangle {
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            width: parent.width * Math.max(0, Math.min(1, root.progress))
            color: root.accentRed

            Behavior on width {
                enabled: root.animationsEnabled
                NumberAnimation { duration: 160; easing.type: Easing.OutCubic }
            }
        }
    }
}
