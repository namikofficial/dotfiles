import QtQuick
import Quickshell
import Quickshell._Window
import "../theme" as Theme

// Tooltips must be a separate popup surface. A child of Bar.qml is clipped to
// the bar's 56px layer-shell surface, so its lower half can never be visible.
// The popup is content-sized and clamped to the target window's edges so it
// never renders off-screen or spans a fixed 220px for a short label.
PopupWindow {
    id: root

    property string text: "Tooltip"
    property Item target
    property bool targetHovered: target && target.hovered === true

    readonly property int edgeMargin: Theme.Tokens.scaled(Theme.Tokens.spacingSm)
    readonly property int gap: Theme.Tokens.scaled(Theme.Tokens.spacingXs)
    readonly property int pad: Theme.Tokens.scaled(Theme.Tokens.spacingSm)
    readonly property real maxWidth: Theme.Tokens.scaled(280)
    readonly property point targetPos: {
        if (!root.target || typeof root.target.mapToItem !== "function") return Qt.point(0, 0);
        try { return root.target.mapToItem(null, 0, 0); } catch (error) { return Qt.point(0, 0); }
    }
    readonly property real windowWidth: root.target && root.target.window ? root.target.window.width : 0
    readonly property real windowHeight: root.target && root.target.window ? root.target.window.height : 0
    // Measured with a hidden unwrapped copy so width never depends on itself.
    readonly property real naturalWidth: measure.implicitWidth + pad * 2
    implicitWidth: Math.min(maxWidth, Math.max(Theme.Tokens.scaled(48), Math.ceil(naturalWidth)))
    implicitHeight: Math.ceil(label.implicitHeight) + pad * 2
    readonly property real desiredX: targetPos.x + (target ? target.width : 0) / 2 - implicitWidth / 2
    readonly property real clampedX: windowWidth > 0
        ? Math.max(edgeMargin, Math.min(desiredX, Math.max(edgeMargin, windowWidth - implicitWidth - edgeMargin)))
        : desiredX
    readonly property bool placeBelow: windowHeight <= 0
        || targetPos.y + (target ? target.height : 0) + gap + implicitHeight <= windowHeight - edgeMargin

    visible: target && targetHovered && text !== ""
    color: "transparent"
    anchor.window: target && target.window ? target.window : null
    anchor.item: target ? target : null
    anchor.rect.x: target ? clampedX - targetPos.x : 0
    anchor.rect.y: target ? (placeBelow ? target.height + gap : -implicitHeight - gap) : 0

    Rectangle {
        anchors.fill: parent
        radius: Theme.Tokens.radiusMd
        color: Theme.Tokens.surfaceInverseSurface
        border.color: Theme.Tokens.outlineStrong
        border.width: 1

        Text {
            id: measure
            visible: false
            text: root.text
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyBodySmall
        }

        Text {
            id: label
            x: root.pad
            y: root.pad
            width: root.implicitWidth - root.pad * 2
            text: root.text
            color: Theme.Tokens.surfaceInverseOnSurface
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyBodySmall
            wrapMode: Text.Wrap
            horizontalAlignment: Text.AlignHCenter
        }
    }
}
