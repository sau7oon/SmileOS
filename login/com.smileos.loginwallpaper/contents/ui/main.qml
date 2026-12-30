/*
    SPDX-License-Identifier: GPL-2.0-or-later
    SmileOS V1 — Machine Access Login & Lockscreen Wallpaper (Plasma 6)
    Designed for native centered kscreenlocker / plasmalogin controls with zero overlap
    and no duplicate clock widget.
*/

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid

WallpaperItem {
    id: root

    readonly property real uiScale: Math.max(0.65, Math.min(width / 1920, height / 1200))
    readonly property string monoFont: "VCR OSD Mono"
    readonly property color accentRed: "#E60019"
    readonly property color textPrimary: "#FFFFFF"
    readonly property color textMuted: "#8C8C8C"
    readonly property color frameBorder: "#3A3A3A"
    readonly property color hairlineWhite: Qt.rgba(1, 1, 1, 0.35)

    readonly property bool showHud: root.configuration && root.configuration.ShowHud !== undefined ? root.configuration.ShowHud : true
    readonly property bool showGrid: root.configuration && root.configuration.ShowGrid !== undefined ? root.configuration.ShowGrid : true
    readonly property bool showCrimsonStripe: root.configuration && root.configuration.ShowCrimsonStripe !== undefined ? root.configuration.ShowCrimsonStripe : true
    readonly property bool showScanline: root.configuration && root.configuration.ShowScanline !== undefined ? root.configuration.ShowScanline : true
    readonly property bool disableBlur: root.configuration && root.configuration.DisableBlur !== undefined ? root.configuration.DisableBlur : true
    property bool hostBlurDisabled: false
    property int blurCheckAttempts: 0

    // Disable only the FastBlur + darkening ShaderEffect inside KDE's host WallpaperFader,
    // leaving WallpaperFader itself active so kscreenlocker password UI animations stay intact.
    function disableHostBlur() {
        if (!root.disableBlur) {
            return;
        }
        var top = root;
        while (top && top.parent) {
            top = top.parent;
        }
        if (!top) {
            return;
        }
        var queue = [top];
        var visited = 0;
        var foundFader = false;
        while (queue.length > 0 && visited < 256) {
            var node = queue.shift();
            visited += 1;
            if (!node) {
                continue;
            }
            if (String(node).indexOf("WallpaperFader") !== -1) {
                var faderKids = node.children;
                if (faderKids) {
                    for (var k = 0; k < faderKids.length; k++) {
                        var kid = faderKids[k];
                        if (!kid) {
                            continue;
                        }
                        var kidName = String(kid);
                        if (kidName.indexOf("FastBlur") !== -1 || kidName.indexOf("Blur") !== -1) {
                            try {
                                kid.radius = 0;
                                kid.visible = false;
                                kid.source = null;
                                foundFader = true;
                            } catch (e1) {}
                        } else if (kidName.indexOf("ShaderEffect") !== -1) {
                            try {
                                if (kid.source && kid.source.live !== undefined) {
                                    kid.source.live = false;
                                }
                                kid.visible = false;
                                foundFader = true;
                            } catch (e2) {}
                        }
                    }
                }
                continue;
            }
            var kids = node.children;
            if (kids) {
                for (var i = 0; i < kids.length; i++) {
                    queue.push(kids[i]);
                }
            }
        }
        if (foundFader) {
            root.hostBlurDisabled = true;
        }
    }

    Component.onCompleted: Qt.callLater(root.disableHostBlur)
    onParentChanged: Qt.callLater(root.disableHostBlur)

    Timer {
        id: blurGuardTimer
        interval: 100
        repeat: true
        running: root.disableBlur && !root.hostBlurDisabled && root.blurCheckAttempts < 8
        onTriggered: {
            root.blurCheckAttempts += 1;
            root.disableHostBlur();
        }
    }

    // Pure black background
    Rectangle {
        anchors.fill: parent
        color: "#000000"
    }

    // Subtle global engineering grid behind the entire screen
    Canvas {
        id: bgGridCanvas
        anchors.fill: parent
        visible: root.showGrid
        renderStrategy: Canvas.Cooperative
        opacity: 0.55
        onWidthChanged: requestPaint()
        onHeightChanged: requestPaint()

        onPaint: {
            var ctx = getContext("2d");
            ctx.reset();
            var step = Math.round(64 * root.uiScale);
            if (step < 16) {
                return;
            }
            ctx.strokeStyle = "#161616";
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

    Item {
        id: hudLayer
        anchors.fill: parent
        visible: root.showHud

        // TOP BAR (no duplicate clock/battery — keeps native KDE greeter clean)
        Item {
            id: topBar
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.round(42 * root.uiScale)

            Row {
                anchors.left: parent.left
                anchors.leftMargin: 32 * root.uiScale
                anchors.verticalCenter: parent.verticalCenter
                spacing: 14 * root.uiScale

                Text {
                    text: "V1"
                    color: root.textPrimary
                    font.family: root.monoFont
                    font.pixelSize: 22 * root.uiScale
                    font.weight: Font.Black
                    font.italic: true
                    font.letterSpacing: 1.4 * root.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                }

                Rectangle {
                    width: 1
                    height: 18 * root.uiScale
                    color: root.hairlineWhite
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: "SmileOS"
                    color: root.textPrimary
                    font.family: root.monoFont
                    font.pixelSize: 18 * root.uiScale
                    font.letterSpacing: 2.0 * root.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Row {
                anchors.right: parent.right
                anchors.rightMargin: 32 * root.uiScale
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10 * root.uiScale

                Rectangle {
                    width: 7 * root.uiScale
                    height: 7 * root.uiScale
                    color: root.accentRed
                    anchors.verticalCenter: parent.verticalCenter
                }

                Text {
                    text: "MACHINE INTERFACE // LOCKED"
                    color: root.textMuted
                    font.family: root.monoFont
                    font.pixelSize: 13 * root.uiScale
                    font.letterSpacing: 1.8 * root.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: root.hairlineWhite
            }
        }

        // BOTTOM BAR (center kept completely clear for KDE action icons)
        Item {
            id: bottomBar
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: Math.round(38 * root.uiScale)

            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                height: 1
                color: root.hairlineWhite
            }

            Text {
                anchors.left: parent.left
                anchors.leftMargin: 32 * root.uiScale
                anchors.verticalCenter: parent.verticalCenter
                text: "FEDORA KDE  |  PLASMA (WAYLAND)"
                color: root.textMuted
                font.family: root.monoFont
                font.pixelSize: 13 * root.uiScale
                font.letterSpacing: 1.6 * root.uiScale
            }

            Text {
                anchors.right: parent.right
                anchors.rightMargin: 32 * root.uiScale
                anchors.verticalCenter: parent.verticalCenter
                text: "SMILE OS 0.1.0-ALPHA  //  V1"
                color: root.textMuted
                font.family: root.monoFont
                font.pixelSize: 13 * root.uiScale
                font.letterSpacing: 1.6 * root.uiScale
            }
        }

        // CENTER TERMINAL FRAME (native kscreenlocker/plasmalogin controls sit cleanly inside)
        Rectangle {
            id: centerFrame
            anchors.centerIn: parent
            width: Math.round(500 * root.uiScale)
            height: Math.round(420 * root.uiScale)
            color: "#070707"
            border.width: 1
            border.color: root.frameBorder

            // Top crimson accent strip
            Rectangle {
                anchors.top: parent.top
                anchors.left: parent.left
                anchors.right: parent.right
                height: Math.max(2, Math.round(3 * root.uiScale))
                color: root.accentRed
            }

            // White corner ticks
            Canvas {
                anchors.fill: parent
                renderStrategy: Canvas.Cooperative
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var b = Math.round(14 * root.uiScale);
                    ctx.strokeStyle = "#FFFFFF";
                    ctx.lineWidth = 1.5;

                    ctx.beginPath();
                    // Top-left
                    ctx.moveTo(0, b); ctx.lineTo(0, 0); ctx.lineTo(b, 0);
                    // Top-right
                    ctx.moveTo(width - b, 0); ctx.lineTo(width, 0); ctx.lineTo(width, b);
                    // Bottom-left
                    ctx.moveTo(0, height - b); ctx.lineTo(0, height); ctx.lineTo(b, height);
                    // Bottom-right
                    ctx.moveTo(width - b, height); ctx.lineTo(width, height); ctx.lineTo(width, height - b);
                    ctx.stroke();
                }
            }

            // Top-inside header
            Text {
                anchors.top: parent.top
                anchors.topMargin: 16 * root.uiScale
                anchors.horizontalCenter: parent.horizontalCenter
                text: "AUTHENTICATION // MACHINE ACCESS"
                color: root.textMuted
                font.family: root.monoFont
                font.pixelSize: 12 * root.uiScale
                font.letterSpacing: 2.0 * root.uiScale
            }

            // Bottom-inside status row
            Row {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 16 * root.uiScale
                anchors.horizontalCenter: parent.horizontalCenter
                spacing: 10 * root.uiScale

                Rectangle {
                    width: 8 * root.uiScale
                    height: 8 * root.uiScale
                    color: root.accentRed
                    anchors.verticalCenter: parent.verticalCenter

                    SequentialAnimation on opacity {
                        loops: Animation.Infinite
                        NumberAnimation { from: 0.35; to: 1.0; duration: 1100; easing.type: Easing.InOutSine }
                        NumberAnimation { from: 1.0; to: 0.35; duration: 1100; easing.type: Easing.InOutSine }
                    }
                }

                Text {
                    text: "PAM AUTHENTICATION READY"
                    color: root.textPrimary
                    font.family: root.monoFont
                    font.pixelSize: 12 * root.uiScale
                    font.letterSpacing: 1.8 * root.uiScale
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }

        // LEFT COLUMN: MACHINE ACCESS ///
        Item {
            id: leftColumn
            anchors.left: parent.left
            anchors.leftMargin: 52 * root.uiScale
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(540 * root.uiScale, Math.max(240 * root.uiScale, (parent.width - centerFrame.width) / 2 - 80 * root.uiScale))
            height: leftContent.implicitHeight

            Column {
                id: leftContent
                anchors.left: parent.left
                anchors.right: parent.right
                spacing: 16 * root.uiScale

                Column {
                    spacing: 2 * root.uiScale

                    Text {
                        text: "MACHINE"
                        color: root.textPrimary
                        font.family: root.monoFont
                        font.pixelSize: Math.min(78 * root.uiScale, leftColumn.width * 0.145)
                        font.weight: Font.Black
                        font.letterSpacing: 3.0 * root.uiScale
                        lineHeight: 0.92
                    }

                    Row {
                        spacing: 20 * root.uiScale

                        Text {
                            text: "ACCESS"
                            color: root.textPrimary
                            font.family: root.monoFont
                            font.pixelSize: Math.min(78 * root.uiScale, leftColumn.width * 0.145)
                            font.weight: Font.Black
                            font.letterSpacing: 3.0 * root.uiScale
                            lineHeight: 0.92
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        Row {
                            spacing: 9 * root.uiScale
                            anchors.verticalCenter: parent.verticalCenter

                            Repeater {
                                model: 3
                                Rectangle {
                                    width: Math.max(8, 13 * root.uiScale)
                                    height: Math.min(52 * root.uiScale, leftColumn.width * 0.098)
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
                }

                Text {
                    text: "SYSTEM READY  /  AWAITING LOGIN"
                    color: root.textPrimary
                    font.family: root.monoFont
                    font.pixelSize: 15 * root.uiScale
                    font.letterSpacing: 2.2 * root.uiScale
                    opacity: 0.9
                }

                Rectangle {
                    width: Math.min(leftColumn.width, 400 * root.uiScale)
                    height: 1
                    color: root.hairlineWhite
                }

                // Technical identity readout
                Column {
                    width: Math.min(leftColumn.width, 400 * root.uiScale)
                    spacing: 10 * root.uiScale

                    Repeater {
                        model: [
                            { label: "UNIT",      value: "V1",                                                    accent: true },
                            { label: "INTERFACE", value: "SMILE OS",                                              accent: false },
                            { label: "SESSION",   value: "LOCKED",                                                accent: true },
                            { label: "DISPLAY",   value: Math.round(root.width) + "x" + Math.round(root.height), accent: false },
                            { label: "SECURITY",  value: "PAM / WAYLAND",                                         accent: false }
                        ]

                        RowLayout {
                            width: Math.min(leftColumn.width, 400 * root.uiScale)

                            Text {
                                text: modelData.label
                                color: root.textMuted
                                font.family: root.monoFont
                                font.pixelSize: 14 * root.uiScale
                                font.letterSpacing: 2.0 * root.uiScale
                                Layout.fillWidth: true
                            }

                            Text {
                                text: modelData.value
                                color: modelData.accent ? root.accentRed : root.textPrimary
                                font.family: root.monoFont
                                font.pixelSize: 14 * root.uiScale
                                font.weight: Font.Bold
                                font.letterSpacing: 1.8 * root.uiScale
                            }
                        }
                    }
                }
            }
        }

        // RIGHT COLUMN: Canonical ULTRAKILL V1 T-Pose Schematic (Variant B)
        Item {
            id: blueprintArea
            anchors.right: parent.right
            anchors.rightMargin: 36 * root.uiScale
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(640 * root.uiScale, Math.max(360 * root.uiScale, (parent.width - centerFrame.width) * 0.465))
            height: Math.min(parent.height - 116 * root.uiScale, 680 * root.uiScale)

            readonly property real spriteAspect: 960.0 / 876.0
            readonly property real torsoXNorm: 0.5307
            readonly property real spriteWidth: Math.min(width - 60 * root.uiScale, (height - 96 * root.uiScale) * spriteAspect)
            readonly property real spriteHeight: spriteWidth / spriteAspect
            readonly property real spriteX: width - spriteWidth - 8 * root.uiScale
            readonly property real spriteY: (height - spriteHeight - 52 * root.uiScale) / 2 + 8 * root.uiScale
            readonly property real torsoCenterX: spriteX + spriteWidth * torsoXNorm
            readonly property real stripeWidth: spriteWidth * 0.195
            readonly property real stripeX: torsoCenterX - stripeWidth / 2
            readonly property real stripeY: spriteY - 12 * root.uiScale
            readonly property real stripeHeight: spriteHeight + 20 * root.uiScale

            // Crosshairs, dashed Vitruvian circle & dimension rails (uses single global grid)
            Canvas {
                id: blueprintCanvas
                anchors.fill: parent
                renderStrategy: Canvas.Cooperative
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                onPaint: {
                    var ctx = getContext("2d");
                    ctx.reset();
                    var w = width;
                    var h = height;
                    var s = root.uiScale;
                    var spY = blueprintArea.spriteY;
                    var spH = blueprintArea.spriteHeight;
                    var cx = blueprintArea.torsoCenterX;
                    var cy = spY + spH * 0.50;

                    // Dashed Vitruvian circle centered on V1's torso centerline (kept inside frame)
                    var circleR = Math.min(cx - 44 * s, w - cx - 12 * s, spH * 0.49);
                    ctx.save();
                    ctx.strokeStyle = "rgba(255, 255, 255, 0.34)";
                    ctx.lineWidth = 1;
                    ctx.setLineDash([4 * s, 5 * s]);
                    ctx.beginPath();
                    ctx.arc(cx, cy, circleR, 0, Math.PI * 2);
                    ctx.stroke();
                    ctx.restore();

                    // Four corner white '+' crosshairs
                    var cr = 7 * s;
                    var cm = 10 * s;
                    var crossPts = [
                        [cm, cm],
                        [w - cm, cm],
                        [cm, h - cm],
                        [w - cm, h - cm]
                    ];
                    ctx.strokeStyle = "rgba(255, 255, 255, 0.85)";
                    ctx.lineWidth = 1.25;
                    ctx.beginPath();
                    for (var i = 0; i < crossPts.length; i++) {
                        var px = crossPts[i][0];
                        var py = crossPts[i][1];
                        ctx.moveTo(px - cr, py);
                        ctx.lineTo(px + cr, py);
                        ctx.moveTo(px, py - cr);
                        ctx.lineTo(px, py + cr);
                    }
                    ctx.stroke();

                    // Left vertical dimension rail: H 2120 mm
                    var railX = Math.round(28 * s);
                    var railTop = spY + spH * 0.08;
                    var railBot = spY + spH * 0.985;
                    ctx.strokeStyle = "rgba(255, 255, 255, 0.78)";
                    ctx.lineWidth = 1;
                    ctx.beginPath();
                    ctx.moveTo(railX, railTop);
                    ctx.lineTo(railX, railBot);
                    ctx.moveTo(railX - 6 * s, railTop);
                    ctx.lineTo(railX + 6 * s, railTop);
                    ctx.moveTo(railX - 6 * s, railBot);
                    ctx.lineTo(railX + 6 * s, railBot);
                    ctx.stroke();

                    // Bottom horizontal dimension rail: W 2870 mm
                    var hRailY = spY + spH + 26 * s;
                    var hLeft = railX + 18 * s;
                    var hRight = w - 16 * s;
                    ctx.beginPath();
                    ctx.moveTo(hLeft, hRailY);
                    ctx.lineTo(hRight, hRailY);
                    ctx.moveTo(hLeft, hRailY - 6 * s);
                    ctx.lineTo(hLeft, hRailY + 6 * s);
                    ctx.moveTo(hRight, hRailY - 6 * s);
                    ctx.lineTo(hRight, hRailY + 6 * s);
                    ctx.stroke();
                }
            }

            // Vertical crimson #E60019 accent stripe behind V1 torso
            Rectangle {
                id: crimsonStripe
                visible: root.showCrimsonStripe
                x: blueprintArea.stripeX
                y: blueprintArea.stripeY
                width: blueprintArea.stripeWidth
                height: blueprintArea.stripeHeight
                color: root.accentRed

                // Reference 1 white '+' mark inside top-right corner of red stripe
                Canvas {
                    anchors.top: parent.top
                    anchors.right: parent.right
                    anchors.topMargin: 6 * root.uiScale
                    anchors.rightMargin: 8 * root.uiScale
                    width: 12 * root.uiScale
                    height: 12 * root.uiScale
                    renderStrategy: Canvas.Cooperative
                    onWidthChanged: requestPaint()
                    onPaint: {
                        var ctx = getContext("2d");
                        ctx.reset();
                        ctx.strokeStyle = "#FFFFFF";
                        ctx.lineWidth = 1.5;
                        ctx.beginPath();
                        ctx.moveTo(0, height / 2);
                        ctx.lineTo(width, height / 2);
                        ctx.moveTo(width / 2, 0);
                        ctx.lineTo(width / 2, height);
                        ctx.stroke();
                    }
                }
            }

            // Canonical ULTRAKILL V1 T-pose schematic (transparent background + in-game lore text)
            Image {
                id: v1BlueprintImage
                x: blueprintArea.spriteX
                y: blueprintArea.spriteY
                width: blueprintArea.spriteWidth
                height: blueprintArea.spriteHeight
                source: Qt.resolvedUrl("../images/v1_ultrakill_schematic.png")
                fillMode: Image.PreserveAspectFit
                smooth: true
                mipmap: true
            }

            // Lightweight GPU-composited scanline sweep
            Rectangle {
                visible: root.showScanline
                x: blueprintArea.stripeX - 18 * root.uiScale
                width: blueprintArea.stripeWidth + 36 * root.uiScale
                height: Math.max(1, Math.round(2 * root.uiScale))
                color: Qt.rgba(1, 1, 1, 0.34)
                y: blueprintArea.stripeY

                SequentialAnimation on y {
                    loops: Animation.Infinite
                    running: root.showScanline && root.showHud
                    NumberAnimation {
                        from: blueprintArea.stripeY
                        to: blueprintArea.stripeY + blueprintArea.stripeHeight - 2
                        duration: 4800
                        easing.type: Easing.InOutSine
                    }
                    NumberAnimation {
                        from: blueprintArea.stripeY + blueprintArea.stripeHeight - 2
                        to: blueprintArea.stripeY
                        duration: 4800
                        easing.type: Easing.InOutSine
                    }
                }
            }

            // Rotated vertical dimension label: H 2120 mm
            Text {
                x: 14 * root.uiScale - width / 2
                y: blueprintArea.spriteY + blueprintArea.spriteHeight * 0.53 - height / 2
                text: "H 2120 mm"
                color: root.textMuted
                font.family: root.monoFont
                font.pixelSize: 11 * root.uiScale
                font.letterSpacing: 1.4 * root.uiScale
                rotation: -90
            }

            // Horizontal dimension label: W 2870 mm
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.horizontalCenterOffset: 15 * root.uiScale
                y: blueprintArea.spriteY + blueprintArea.spriteHeight + 36 * root.uiScale
                text: "W 2870 mm"
                color: root.textMuted
                font.family: root.monoFont
                font.pixelSize: 11 * root.uiScale
                font.letterSpacing: 1.4 * root.uiScale
            }
        }
    }
}
