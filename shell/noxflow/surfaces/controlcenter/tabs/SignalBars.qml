import QtQuick
import "../../../theme" as Theme

// SignalBars — four-bar Wi-Fi signal strength indicator.
Row {
    id: root

    property real strength: 0
    property color activeColor: Theme.Tokens.stateSuccess
    property color inactiveColor: Theme.Tokens.outlineSubtle
    spacing: 2
    height: 14
    width: 4 * 3 + 3 * spacing
    readonly property int lit: strength <= 0 ? 0 : Math.max(1, Math.min(4, Math.ceil(Number(strength) / 25)))

    Repeater {
        model: 4
        delegate: Rectangle {
            required property int index
            width: 3
            height: 4 + index * 3
            y: root.height - height
            radius: 1
            color: index < root.lit ? root.activeColor : root.inactiveColor
        }
    }
}
