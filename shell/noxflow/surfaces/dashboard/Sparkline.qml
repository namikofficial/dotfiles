import QtQuick
import "../../theme" as Theme

// Sparkline — lightweight polyline for the dashboard's live resource drawer.
Item {
    id: root

    property var values: []
    property color lineColor: Theme.Tokens.tonalPrimary
    property real minValue: 0
    property real maxValue: 100
    property real lineWidth: Theme.Tokens.scaled(1.5)

    onValuesChanged: canvas.requestPaint()
    onLineColorChanged: canvas.requestPaint()
    onWidthChanged: canvas.requestPaint()
    onHeightChanged: canvas.requestPaint()

    Canvas {
        id: canvas
        anchors.fill: parent
        antialiasing: true
        onPaint: {
            var ctx = getContext("2d");
            ctx.clearRect(0, 0, width, height);
            var list = root.values || [];
            if (list.length < 2 || width <= 0 || height <= 0) return;
            var range = root.maxValue - root.minValue;
            if (!(range > 0)) range = 1;
            ctx.beginPath();
            ctx.lineWidth = root.lineWidth;
            ctx.strokeStyle = root.lineColor;
            ctx.lineJoin = "round";
            ctx.lineCap = "round";
            for (var i = 0; i < list.length; i++) {
                var x = (i / (list.length - 1)) * width;
                var value = Number(list[i]);
                if (!isFinite(value)) value = root.minValue;
                var clamped = Math.max(root.minValue, Math.min(root.maxValue, value));
                var y = height - ((clamped - root.minValue) / range) * height;
                if (i === 0) ctx.moveTo(x, y);
                else ctx.lineTo(x, y);
            }
            ctx.stroke();
        }
    }
}
