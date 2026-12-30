import QtQuick

Canvas {
    id: chart
    renderStrategy: Canvas.Cooperative
    property var points: []
    property real minValue: 0
    property real maxValue: 100
    property color lineColor: "#FFFFFF"
    property color baselineColor: "#2E2E2E"
    property string _lastSig: ""

    function maybePaint() {
        var arr = chart.points || []
        var sig = arr.join(",") + "|" + String(chart.lineColor) + "|" + Math.round(width) + "x" + Math.round(height)
        if (sig === chart._lastSig) return
        chart._lastSig = sig
        requestPaint()
    }

    onPointsChanged: maybePaint()
    onLineColorChanged: maybePaint()
    onWidthChanged: maybePaint()
    onHeightChanged: maybePaint()

    onPaint: {
        var ctx = getContext("2d")
        ctx.clearRect(0, 0, width, height)
        var w = width
        var h = height
        if (w <= 2 || h <= 2) return

        // Subtle baseline
        ctx.strokeStyle = chart.baselineColor
        ctx.lineWidth = 1
        ctx.beginPath()
        ctx.moveTo(0, h - 1)
        ctx.lineTo(w, h - 1)
        ctx.stroke()

        var arr = chart.points || []
        if (arr.length < 2) return

        var span = Math.max(1, chart.maxValue - chart.minValue)
        var maxSlots = 60
        var stepX = w / (maxSlots - 1)
        var startIdx = Math.max(0, arr.length - maxSlots)
        var offsetX = w - (Math.min(arr.length, maxSlots) - 1) * stepX

        ctx.strokeStyle = chart.lineColor
        ctx.lineWidth = 1.25
        ctx.lineJoin = "miter"
        ctx.beginPath()
        var started = false
        for (var i = startIdx; i < arr.length; i++) {
            var v = arr[i]
            if (v === null || v === undefined || isNaN(v)) {
                started = false
                continue
            }
            var norm = Math.max(0, Math.min(1, (Number(v) - chart.minValue) / span))
            var x = offsetX + (i - startIdx) * stepX
            var y = (h - 2) - norm * (h - 4)
            if (!started) {
                ctx.moveTo(x, y)
                started = true
            } else {
                ctx.lineTo(x, y)
            }
        }
        ctx.stroke()
    }
}
