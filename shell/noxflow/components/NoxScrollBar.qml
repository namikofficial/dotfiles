import QtQuick
import QtQuick.Controls
import "../theme" as Theme

// NoxScrollBar — the themed thin overlay scrollbar used by every Flickable.
//
// Base it on QtQuick.Controls.ScrollBar so `ScrollBar.vertical:
// Components.NoxScrollBar {}` keeps the standard attach semantics while the
// painted indicator follows the NoxFlow token ladder.

ScrollBar {
    id: root

    policy: ScrollBar.AsNeeded
    orientation: Qt.Vertical
    minimumSize: 0.12
    padding: 0
    implicitWidth: Theme.Tokens.scaled(6)
    implicitHeight: Theme.Tokens.scaled(6)

    contentItem: Rectangle {
        implicitWidth: Theme.Tokens.scaled(4)
        implicitHeight: Theme.Tokens.scaled(4)
        radius: Math.min(width, height) / 2
        color: root.pressed
            ? Theme.Tokens.tonalPrimary
            : root.hovered
                ? Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary, 0.78)
                : Theme.Tokens.withAlpha(Theme.Tokens.outlineStrong, 0.62)
        opacity: root.size < 1.0 ? 1.0 : 0.0

        Behavior on color { ColorAnimation { duration: Theme.Tokens.durationShort; easing.type: Easing.InOutCubic } }
        Behavior on opacity { NumberAnimation { duration: Theme.Tokens.durationShort; easing.type: Easing.OutCubic } }
    }
    background: Item {}
}
