import QtQuick
import org.kde.kwin.decoration

Decoration {
    id: root

    property bool animate: false
    readonly property bool isActive: decoration.client.active
    readonly property bool isMaximized: decoration.client.maximized

    readonly property color colBg: "#000000"
    readonly property color colBorderActive: "#E60019"
    readonly property color colBorderInactive: "#2E2E2E"
    readonly property color colTextActive: "#FFFFFF"
    readonly property color colTextInactive: "#7A7A7A"
    readonly property color colAccent: "#E60019"
    readonly property string smileFont: "VCR OSD Mono"

    readonly property color borderCol: isActive ? colBorderActive : colBorderInactive
    readonly property color textCol: isActive ? colTextActive : colTextInactive

    Component.onCompleted: {
        borders.left = 2
        borders.right = 2
        borders.top = 30
        borders.bottom = 2
        maximizedBorders.left = 0
        maximizedBorders.right = 0
        maximizedBorders.top = 28
        maximizedBorders.bottom = 0
        padding.left = 0
        padding.right = 0
        padding.top = 0
        padding.bottom = 0
        root.animate = true
    }

    DecorationOptions {
        id: options
        deco: decoration
    }

    Item {
        id: titleRect
        x: root.isMaximized ? 0 : borders.left
        y: 0
        width: decoration.client.width
        height: root.isMaximized ? maximizedBorders.top : borders.top
        Component.onCompleted: {
            decoration.installTitleItem(titleRect)
        }
    }

    // Crisp flat window background & 1.5px sharp border (no blur, no rounding)
    Rectangle {
        id: frameRect
        anchors.fill: parent
        color: root.colBg
        border.color: root.borderCol
        border.width: root.isMaximized ? 0 : 1.5
        radius: 0

        Behavior on border.color {
            enabled: root.animate
            ColorAnimation { duration: 100 }
        }
    }

    // Titlebar bottom hairline divider
    Rectangle {
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: root.isMaximized ? 0 : 1
        anchors.rightMargin: root.isMaximized ? 0 : 1
        y: (root.isMaximized ? 28 : 30) - 1
        height: 1
        color: root.isActive ? "#2E2E2E" : "#1A1A1A"
    }

    // Left V1 index badge (matches Reference 2 Dolphin titlebar)
    Text {
        id: v1Badge
        text: "V1"
        color: root.isActive ? root.colAccent : "#5A1A20"
        font.family: root.smileFont
        font.pixelSize: 13
        font.bold: true
        font.italic: true
        font.letterSpacing: 0.6
        anchors.left: parent.left
        anchors.leftMargin: root.isMaximized ? 10 : 12
        anchors.verticalCenter: titleRect.verticalCenter
    }

    // Window caption
    Text {
        id: caption
        text: decoration.client.caption
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignLeft
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        color: root.textCol
        font.family: root.smileFont
        font.pixelSize: 12
        renderType: Text.NativeRendering
        anchors {
            left: v1Badge.right
            right: rightButtonsRow.left
            top: parent.top
            leftMargin: 10
            rightMargin: 12
        }
        height: root.isMaximized ? 28 : 30

        Behavior on color {
            enabled: root.animate
            ColorAnimation { duration: 100 }
        }
    }

    // Right minimalist flat white control buttons (Minimize, Maximize/Restore, Close)
    Row {
        id: rightButtonsRow
        spacing: 4
        anchors {
            right: parent.right
            rightMargin: root.isMaximized ? 6 : 8
            verticalCenter: titleRect.verticalCenter
        }

        Repeater {
            model: options.titleButtonsRight
            delegate: DecorationButton {
                id: btn
                required property int modelData
                buttonType: modelData
                width: modelData === DecorationOptions.DecorationButtonClose ? 26 : 24
                height: 22
                visible: modelData !== DecorationOptions.DecorationButtonQuickHelp || decoration.client.providesContextHelp

                readonly property bool isClose: modelData === DecorationOptions.DecorationButtonClose
                readonly property bool isMax: modelData === DecorationOptions.DecorationButtonMaximizeRestore
                readonly property bool isMin: modelData === DecorationOptions.DecorationButtonMinimize

                Rectangle {
                    anchors.fill: parent
                    radius: 0
                    color: {
                        if (btn.isClose && (btn.hovered || btn.pressed)) return root.colAccent
                        if (btn.pressed) return "#2A2A2A"
                        if (btn.hovered) return "#1C1C1C"
                        return "transparent"
                    }
                    border.color: {
                        if (btn.isClose && (btn.hovered || btn.pressed)) return root.colAccent
                        if (btn.hovered || btn.pressed) return "#FFFFFF"
                        return "transparent"
                    }
                    border.width: 1

                    Canvas {
                        anchors.fill: parent
                        property bool hov: btn.hovered
                        property bool prs: btn.pressed
                        property bool act: root.isActive
                        property bool maxd: root.isMaximized
                        onHovChanged: requestPaint()
                        onPrsChanged: requestPaint()
                        onActChanged: requestPaint()
                        onMaxdChanged: requestPaint()
                        onPaint: {
                            var ctx = getContext("2d")
                            ctx.clearRect(0, 0, width, height)
                            var cx = Math.round(width / 2)
                            var cy = Math.round(height / 2)
                            ctx.strokeStyle = (btn.hovered || btn.pressed || root.isActive) ? "#FFFFFF" : "#7A7A7A"
                            ctx.lineWidth = 1.4
                            ctx.beginPath()
                            if (btn.isMin) {
                                ctx.moveTo(cx - 5, cy + 2.5)
                                ctx.lineTo(cx + 5, cy + 2.5)
                            } else if (btn.isMax) {
                                if (root.isMaximized) {
                                    ctx.rect(cx - 4.5, cy - 2, 7, 6.5)
                                    ctx.moveTo(cx - 2, cy - 2)
                                    ctx.lineTo(cx - 2, cy - 4.5)
                                    ctx.lineTo(cx + 4.5, cy - 4.5)
                                    ctx.lineTo(cx + 4.5, cy + 2)
                                    ctx.lineTo(cx + 2.5, cy + 2)
                                } else {
                                    ctx.rect(cx - 4.5, cy - 4.5, 9, 9)
                                }
                            } else if (btn.isClose) {
                                ctx.moveTo(cx - 4.5, cy - 4.5)
                                ctx.lineTo(cx + 4.5, cy + 4.5)
                                ctx.moveTo(cx + 4.5, cy - 4.5)
                                ctx.lineTo(cx - 4.5, cy + 4.5)
                            } else {
                                ctx.arc(cx, cy, 3, 0, Math.PI * 2)
                            }
                            ctx.stroke()
                        }
                    }
                }
            }
        }
    }
}
