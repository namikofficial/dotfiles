import QtQuick
import QtQuick.Layouts
import "../theme" as Theme
import "../components" as Components

// RailButton — one compact action pill in the vertical left rail.
FocusScope {
    id: root

    property string glyph: ""
    property string label: ""
    property bool active: false
    property bool hovered: false
    property string badge: ""
    property color glyphColor: Theme.Tokens.textSecondary
    signal clicked()

    implicitHeight: Theme.Tokens.scaled(Theme.Tokens.heightChip)
    implicitWidth: Theme.Tokens.scaled(52)
    activeFocusOnTab: true
    Accessible.role: Accessible.Button
    Accessible.name: root.label

    Rectangle {
        anchors.fill: parent
        radius: Theme.Tokens.radiusMd
        color: root.active ? Theme.Tokens.tonalPrimaryContainer
            : root.hovered ? Theme.Tokens.surfaceSurface2 : "transparent"
        border.color: root.active ? Theme.Tokens.tonalPrimary
            : root.activeFocus ? Theme.Tokens.outlineFocus : "transparent"
        border.width: root.active || root.activeFocus ? 1 : 0
        Behavior on color { ColorAnimation { duration: Theme.Tokens.durationShort } }
    }
    ColumnLayout {
        anchors.centerIn: parent
        spacing: 0
        Text {
            Layout.alignment: Qt.AlignHCenter
            text: root.glyph
            color: root.active ? Theme.Tokens.tonalOnPrimaryContainer : root.glyphColor
            font.family: Theme.Tokens.iconFont
            font.pixelSize: Theme.Tokens.iconSm
        }
        Text {
            Layout.alignment: Qt.AlignHCenter
            visible: root.badge !== ""
            text: root.badge
            color: root.active ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textMuted
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelSmall
            font.bold: true
        }
    }
    HoverHandler {
        cursorShape: Qt.PointingHandCursor
        onHoveredChanged: root.hovered = hovered
    }
    TapHandler { onTapped: root.clicked() }
    Keys.onReturnPressed: root.clicked()
    Keys.onSpacePressed: root.clicked()

    Components.Tooltip {
        target: root
        text: root.label
    }
}
