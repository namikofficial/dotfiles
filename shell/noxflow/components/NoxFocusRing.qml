import QtQuick
import "../theme" as Theme

// NoxFocusRing — keyboard focus ring shared by every focusable control.
//
// Place as a child of a FocusScope: it tracks the parent's activeFocus and
// paints an animated 2px outline. `target` defaults to the parent control so
// callers only need to supply the matching corner radius.

Rectangle {
    id: root

    property Item target: parent
    property real cornerRadius: Theme.Tokens.radiusMd
    readonly property bool focused: root.target ? root.target.activeFocus === true : false

    anchors.fill: parent
    radius: root.cornerRadius
    // Stay visible through the fade-out so the opacity animation actually runs.
    visible: root.focused || root.opacity > 0
    color: "transparent"
    border.color: Theme.Tokens.outlineFocus
    border.width: 2
    opacity: root.focused ? 1.0 : 0.0
    z: 100
    Accessible.ignored: true

    Behavior on opacity {
        enabled: !Theme.Tokens.reducedMotion
        NumberAnimation { duration: Theme.Tokens.duration(Theme.Tokens.motionMicro); easing.type: Easing.OutCubic }
    }
}
