import QtQuick
import "../theme" as Theme

// NoxGlassCard — Contract A glass card primitive.
//
// A restrained frosted card with a 1px top specular rim and a two-layer
// ambient shadow. It is the instant fallback for NoxLiquidGlass when the
// shader or ScreencopyView is unavailable, and the visual base for Frosted
// mode. Children declared inside a NoxGlassCard render above the glass layer.

Item {
    id: root

    // ── Presentation ──
    property color tonalColor: Theme.Tokens.surfaceBase
    property color contentColor: Theme.Tokens.textPrimary
    property int cornerRadius: Theme.Tokens.radiusLg
    property int elevationLevel: Theme.Tokens.elevationMedium
    property bool interactive: false
    property bool hovered: false
    property bool pressed: false
    property bool showShadow: true
    property real glassAlpha: Theme.Tokens.glassCardAlpha
    property color borderColor: Theme.Tokens.glass(Theme.Tokens.outlineSubtle, Theme.Tokens.glassBorderAlpha)
    property int borderWidth: 1

    default property alias content: contentLayer.data
    clip: false

    // ── Layered ambient shadow ──
    Rectangle {
        visible: root.showShadow && root.elevationLevel > 0 && !Theme.Tokens.glassSolid
        anchors.fill: parent
        anchors.topMargin: Theme.Tokens.scaled(6)
        radius: root.cornerRadius
        color: Theme.Tokens.withAlpha(Theme.Tokens.shadowAmbient,
            root.elevationLevel >= Theme.Tokens.elevationOverlay ? 0.34 : 0.22)
        opacity: 0.8
        z: 0
    }
    Rectangle {
        visible: root.showShadow && root.elevationLevel > 0 && !Theme.Tokens.glassSolid
        anchors.fill: parent
        anchors.topMargin: Theme.Tokens.scaled(2)
        radius: root.cornerRadius
        color: Theme.Tokens.withAlpha(Theme.Tokens.shadowAmbient,
            root.elevationLevel >= Theme.Tokens.elevationHigh ? 0.42 : 0.28)
        z: 0
    }

    // ── Glass body ──
    Rectangle {
        id: body
        anchors.fill: parent
        radius: root.cornerRadius
        color: root.pressed
            ? Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHighest, Math.min(1, root.glassAlpha + 0.08))
            : root.hovered && root.interactive
                ? Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, Math.min(1, root.glassAlpha + 0.06))
                : Theme.Tokens.glass(root.tonalColor, root.glassAlpha)
        border.color: root.borderColor
        border.width: root.borderWidth
        z: 0

        // Top specular rim: a hairline highlight across the top edge that
        // reads as polished glass without adding a full inner stroke.
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: root.cornerRadius
            anchors.rightMargin: root.cornerRadius
            height: Theme.Tokens.scaled(1)
            color: Theme.Tokens.glassRimTop
            opacity: Theme.Tokens.glassSolid ? 0.35 : 0.9
        }
    }

    Item {
        id: contentLayer
        anchors.fill: parent
        z: 1
    }
}
