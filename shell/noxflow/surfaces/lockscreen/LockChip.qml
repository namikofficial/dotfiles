import QtQuick
import QtQuick.Layouts
import "../../theme" as Theme

// LockChip — compact glass pill used by the lockscreen top bar and status row.
Rectangle {
    id: root

    property string glyph: ""
    property string label: ""
    property color accent: Theme.Tokens.textSecondary
    property bool active: false

    implicitWidth: row.implicitWidth + Theme.Tokens.spacingLg
    implicitHeight: Theme.Tokens.scaled(30)
    radius: Theme.Tokens.radiusPill
    clip: true
    color: active
        ? Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary, 0.22)
        : Theme.Tokens.glass(Theme.Tokens.surfaceSurfaceContainerHigh, 0.62)
    border.color: active
        ? Theme.Tokens.withAlpha(Theme.Tokens.tonalPrimary, 0.75)
        : Theme.Tokens.glass(Theme.Tokens.outlineSubtle, 0.6)
    border.width: 1

    RowLayout {
        id: row
        anchors.centerIn: parent
        spacing: Theme.Tokens.spacingXs

        Text {
            visible: root.glyph !== ""
            text: root.glyph
            color: root.active ? Theme.Tokens.tonalPrimary : root.accent
            font.family: Theme.Tokens.iconFont
            font.pixelSize: Theme.Tokens.typographyBodySmall
        }
        Text {
            visible: root.label !== ""
            text: root.label
            color: root.active ? Theme.Tokens.textPrimary : Theme.Tokens.textSecondary
            font.family: Theme.Tokens.typographyFontFamily
            font.pixelSize: Theme.Tokens.typographyLabelSmall
            font.bold: root.active
            elide: Text.ElideRight
            maximumLineCount: 1
        }
    }
}
