import QtQuick
import org.kde.kwin.decoration
import org.kde.kirigami 2.20 as Kirigami

Decoration {
    id: root

    property bool animate: false
    readonly property bool isActive: decoration.client.active
    readonly property bool isMaximized: decoration.client.maximized

    readonly property color colOuterEdgeActive: "#242424"
    readonly property color colOuterEdgeInactive: "#161616"
    readonly property color colFrameBodyActive: "#0E0E0E"
    readonly property color colFrameBodyInactive: "#0A0A0A"
    readonly property color colOuterBevelTLActive: "#6E6E6E"
    readonly property color colOuterBevelTLInactive: "#3A3A3A"
    readonly property color colSeam: "#000000"
    readonly property color colTitleTopActive: "#2C2C2C"
    readonly property color colTitleBotActive: "#202020"
    readonly property color colTitleTopInactive: "#191919"
    readonly property color colTitleBotInactive: "#131313"
    readonly property color colTitleInnerHiActive: "#404040"
    readonly property color colTitleInnerHiInactive: "#242424"
    readonly property color colTitleInnerLeftActive: "#363636"
    readonly property color colTitleInnerLeftInactive: "#1F1F1F"
    readonly property color colTextActive: "#FFFFFF"
    readonly property color colTextInactive: "#808080"
    readonly property string smileFont: "VCR OSD Mono"

    Component.onCompleted: {
        borders.left = 5
        borders.right = 5
        borders.top = 36
        borders.bottom = 5
        maximizedBorders.left = 0
        maximizedBorders.right = 0
        maximizedBorders.top = 32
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

    // Layer 0 (outer edge 1px) + Layer 2 (2px solid sculpted dark frame body at margins 2..3)
    Rectangle {
        id: frameRect
        anchors.fill: parent
        color: root.isActive ? root.colFrameBodyActive : root.colFrameBodyInactive
        border.color: root.isActive ? root.colOuterEdgeActive : root.colOuterEdgeInactive
        border.width: root.isMaximized ? 0 : 1
        radius: 0

        Behavior on border.color {
            enabled: root.animate
            ColorAnimation { duration: 100 }
        }
    }

    // Layer 1 (margins: 1): 1px raised outer 3D bevel (#646464/#343434 top-left, #000000 bottom-right)
    Item {
        anchors.fill: parent
        anchors.margins: 1
        visible: !root.isMaximized

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.isActive ? root.colOuterBevelTLActive : root.colOuterBevelTLInactive
        }
        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: 1
            color: root.isActive ? root.colOuterBevelTLActive : root.colOuterBevelTLInactive
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.colSeam
        }
        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            width: 1
            color: root.colSeam
        }
    }

    // Layer 3 (margins: 4): crisp 1px #000000 inner seam wrapping all four sides around titlebar + client
    Item {
        anchors.fill: parent
        anchors.margins: 4
        visible: !root.isMaximized

        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.colSeam
        }
        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: 1
            color: root.colSeam
        }
        Rectangle {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.colSeam
        }
        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            width: 1
            color: root.colSeam
        }
    }

    // Inset monochrome titlebar plate inside the sculpted 5px frame (4-sided separation)
    Rectangle {
        id: titlebarStrip
        x: root.isMaximized ? 2 : 5
        y: root.isMaximized ? 1 : 5
        width: parent.width - (root.isMaximized ? 4 : 10)
        height: 28
        radius: 0
        gradient: Gradient {
            GradientStop {
                position: 0.0
                color: root.isActive ? root.colTitleTopActive : root.colTitleTopInactive
            }
            GradientStop {
                position: 1.0
                color: root.isActive ? root.colTitleBotActive : root.colTitleBotInactive
            }
        }

        // Crisp 1px top sheen and left edge so the header reads as a machined inset plate
        Rectangle {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right
            height: 1
            color: root.isActive ? root.colTitleInnerHiActive : root.colTitleInnerHiInactive
        }
        Rectangle {
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            width: 1
            color: root.isActive ? root.colTitleInnerLeftActive : root.colTitleInnerLeftInactive
        }
    }

    // Crisp 1px #000000 bottom border of the titlebar plate (leaves 1px #0E0E0E bridge below)
    Rectangle {
        x: titlebarStrip.x
        y: titlebarStrip.y + titlebarStrip.height
        width: titlebarStrip.width
        height: 1
        color: root.colSeam
    }

    // Crisp 1px #000000 seam right above the client window area
    Rectangle {
        x: root.isMaximized ? 0 : 4
        y: (root.isMaximized ? maximizedBorders.top : borders.top) - 1
        width: parent.width - (root.isMaximized ? 0 : 8)
        height: 1
        color: root.colSeam
    }

    // Drag/title hit region placed BEFORE icon & window buttons in Z-order
    Item {
        id: titleRect
        x: titlebarStrip.x
        y: titlebarStrip.y
        width: titlebarStrip.width
        height: titlebarStrip.height
        Component.onCompleted: {
            decoration.installTitleItem(titleRect)
        }
    }

    // Left framed 20x20 application icon (opens window menu; double-click closes)
    Item {
        id: appIconWrap
        width: 20
        height: 20
        opacity: root.isActive ? 1.0 : 0.6
        anchors.left: titlebarStrip.left
        anchors.leftMargin: 5
        anchors.verticalCenter: titlebarStrip.verticalCenter

        Rectangle {
            anchors.fill: parent
            radius: 0
            color: "#0E0E0E"

            // Outer 1px raised bevel (#4E4E4E top-left, #000000 bottom-right)
            Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: "#4E4E4E" }
            Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.left: parent.left; width: 1; color: "#4E4E4E" }
            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: "#000000" }
            Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right; width: 1; color: "#000000" }

            // Inner 1px bevel (#262626 top-left, #070707 bottom-right)
            Item {
                anchors.fill: parent
                anchors.margins: 1
                Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: "#262626" }
                Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.left: parent.left; width: 1; color: "#262626" }
                Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: "#070707" }
                Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right; width: 1; color: "#070707" }
            }
        }

        Kirigami.Icon {
            anchors.centerIn: parent
            width: 14
            height: 14
            source: decoration.client.icon
            smooth: false
        }

        MouseArea {
            anchors.fill: parent
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: decoration.requestShowWindowMenu()
            onDoubleClicked: decoration.requestClose()
        }
    }

    // Dynamic window caption for all applications
    Text {
        id: caption
        text: decoration.client.caption
        textFormat: Text.PlainText
        horizontalAlignment: Text.AlignLeft
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        color: root.isActive ? root.colTextActive : root.colTextInactive
        font.family: root.smileFont
        font.pixelSize: 13
        renderType: Text.NativeRendering
        anchors {
            left: appIconWrap.right
            right: rightButtonsRow.left
            top: titlebarStrip.top
            bottom: titlebarStrip.bottom
            leftMargin: 7
            rightMargin: 10
        }

        Behavior on color {
            enabled: root.animate
            ColorAnimation { duration: 100 }
        }
    }

    // Right chunky 2px double-beveled square switches ([ _ ][ □ ]  [ × ])
    Row {
        id: rightButtonsRow
        spacing: 0
        anchors {
            right: titlebarStrip.right
            rightMargin: 4
            verticalCenter: titlebarStrip.verticalCenter
        }

        Repeater {
            model: options.titleButtonsRight
            delegate: Item {
                id: slot
                required property int modelData
                required property int index

                readonly property bool isClose: modelData === DecorationOptions.DecorationButtonClose
                readonly property bool isMax: modelData === DecorationOptions.DecorationButtonMaximizeRestore
                readonly property bool isMin: modelData === DecorationOptions.DecorationButtonMinimize
                readonly property int gap: index === 0 ? 0 : (isClose ? 4 : 2)

                visible: btn.visible
                width: btn.visible ? (btn.width + gap) : 0
                height: 20

                DecorationButton {
                    id: btn
                    buttonType: slot.modelData
                    width: 22
                    height: 20
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    visible: slot.modelData !== DecorationOptions.DecorationButtonQuickHelp || decoration.client.providesContextHelp

                    readonly property color outerTL: {
                        if (btn.pressed) return "#000000"
                        if (slot.isClose && btn.hovered) return "#FF5C6C"
                        if (btn.hovered) return "#8E8E8E"
                        return root.isActive ? "#767676" : "#444444"
                    }
                    readonly property color outerBR: {
                        if (btn.pressed) return slot.isClose ? "#FF5C6C" : "#6A6A6A"
                        return "#000000"
                    }
                    readonly property color innerTL: {
                        if (btn.pressed) return "#1A1A1A"
                        if (slot.isClose && btn.hovered) return "#D91426"
                        if (btn.hovered) return "#484848"
                        return root.isActive ? "#343434" : "#222222"
                    }
                    readonly property color innerBR: {
                        if (btn.pressed) return "#262626"
                        if (slot.isClose && btn.hovered) return "#5F000A"
                        return "#0A0A0A"
                    }

                    Rectangle {
                        anchors.fill: parent
                        radius: 0
                        color: {
                            if (slot.isClose && btn.pressed) return "#8A000F"
                            if (slot.isClose && btn.hovered) return "#B80014"
                            if (btn.pressed) return "#0D0D0D"
                            if (btn.hovered) return "#2B2B2B"
                            return root.isActive ? "#1E1E1E" : "#141414"
                        }

                        // Outer 1px bevel
                        Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: btn.outerTL }
                        Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.left: parent.left; width: 1; color: btn.outerTL }
                        Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: btn.outerBR }
                        Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right; width: 1; color: btn.outerBR }

                        // Inner 1px bevel (2px total double-bevel)
                        Item {
                            anchors.fill: parent
                            anchors.margins: 1
                            Rectangle { anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: btn.innerTL }
                            Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.left: parent.left; width: 1; color: btn.innerTL }
                            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: btn.innerBR }
                            Rectangle { anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.right: parent.right; width: 1; color: btn.innerBR }
                        }

                        Canvas {
                            anchors.fill: parent
                            property bool hov: btn.hovered
                            property bool prs: btn.pressed
                            property bool act: root.isActive
                            property bool maxd: root.isMaximized
                            Component.onCompleted: requestPaint()
                            onWidthChanged: requestPaint()
                            onHeightChanged: requestPaint()
                            onHovChanged: requestPaint()
                            onPrsChanged: requestPaint()
                            onActChanged: requestPaint()
                            onMaxdChanged: requestPaint()
                            onPaint: {
                                var ctx = getContext("2d")
                                ctx.clearRect(0, 0, width, height)
                                var ox = btn.pressed ? 1 : 0
                                var oy = btn.pressed ? 1 : 0
                                var cx = Math.round(width / 2) + ox
                                var cy = Math.round(height / 2) + oy
                                var fg = (btn.hovered || btn.pressed || root.isActive) ? "#FFFFFF" : "#808080"
                                ctx.strokeStyle = fg
                                ctx.fillStyle = fg
                                if (slot.isMin) {
                                    ctx.fillRect(cx - 4, cy + 2.5, 8, 2)
                                } else if (slot.isMax) {
                                    if (root.isMaximized) {
                                        ctx.lineWidth = 1.2
                                        ctx.beginPath()
                                        ctx.rect(cx - 4, cy - 1, 6, 5.5)
                                        ctx.moveTo(cx - 1.5, cy - 1)
                                        ctx.lineTo(cx - 1.5, cy - 4)
                                        ctx.lineTo(cx + 4.5, cy - 4)
                                        ctx.lineTo(cx + 4.5, cy + 1.5)
                                        ctx.lineTo(cx + 2, cy + 1.5)
                                        ctx.stroke()
                                        ctx.fillRect(cx - 4, cy - 1, 6, 1.8)
                                        ctx.fillRect(cx - 1.5, cy - 4, 6, 1.8)
                                    } else {
                                        ctx.lineWidth = 1.2
                                        ctx.beginPath()
                                        ctx.rect(cx - 4, cy - 4, 8, 8)
                                        ctx.stroke()
                                        ctx.fillRect(cx - 4, cy - 4, 8, 2.4)
                                    }
                                } else if (slot.isClose) {
                                    ctx.lineWidth = 2.0
                                    ctx.lineCap = "square"
                                    ctx.beginPath()
                                    ctx.moveTo(cx - 3.6, cy - 3.6)
                                    ctx.lineTo(cx + 3.6, cy + 3.6)
                                    ctx.moveTo(cx + 3.6, cy - 3.6)
                                    ctx.lineTo(cx - 3.6, cy + 3.6)
                                    ctx.stroke()
                                } else {
                                    ctx.lineWidth = 1.4
                                    ctx.beginPath()
                                    ctx.arc(cx, cy, 3, 0, Math.PI * 2)
                                    ctx.stroke()
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
