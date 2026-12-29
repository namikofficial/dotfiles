import QtQuick
import QtQuick.Layouts
import "../theme" as Theme

FocusScope {
    id: root
    property string iconText: "•"
    property string accessibleName: "Icon button"
    property bool checked: false
    property bool hovered: false
    property bool pressed: false
    signal clicked()
    implicitWidth: Theme.Tokens.scaled(Theme.Tokens.heightIconButton)
    implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightIconButton)
    opacity: enabled ? 1.0 : Theme.Tokens.opacityDisabled
    scale: pressed ? 0.96 : hovered ? 1.03 : 1.0
    focus: false
    activeFocusOnTab: root.enabled
    Accessible.role: Accessible.Button
    Accessible.name: root.accessibleName
    Accessible.checked: root.checked
    Accessible.pressed: root.pressed
    Accessible.focusable: root.enabled

    Rectangle {
        id: background
        anchors.fill: parent
        radius: Theme.Tokens.radiusPill
        color: root.pressed ? Theme.Tokens.withAlpha(Theme.Tokens.statePressedOverlay, 0.16) : root.hovered ? Theme.Tokens.withAlpha(Theme.Tokens.stateHoverOverlay, 0.10) : root.checked ? Theme.Tokens.tonalPrimaryContainer : "transparent"
        border.color: root.checked ? Theme.Tokens.tonalPrimary : "transparent"
        border.width: root.checked ? 1 : 0
    }
    NoxFocusRing { cornerRadius: Theme.Tokens.radiusPill }
    Behavior on scale { NumberAnimation { duration: Theme.Tokens.durationShort; easing.type: Easing.OutCubic } }
    Text { anchors.centerIn: parent; text: root.iconText; color: root.checked ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textPrimary; font.family: Theme.Tokens.iconFont; font.pixelSize: Theme.Tokens.iconMd }
    HoverHandler { cursorShape: Qt.PointingHandCursor; onHoveredChanged: root.hovered = hovered }
    TapHandler {
        onPressedChanged: root.pressed = pressed
        onTapped: {
            if (!root.enabled) return;
            root.forceActiveFocus();
            root.clicked();
        }
    }
    Keys.onSpacePressed: {
        if (root.enabled) root.clicked();
    }
    Keys.onReturnPressed: {
        if (root.enabled) root.clicked();
    }
    Keys.onEnterPressed: {
        if (root.enabled) root.clicked();
    }
}
