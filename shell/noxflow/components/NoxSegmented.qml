import QtQuick
import QtQuick.Layouts
import "../theme" as Theme

// NoxSegmented — compact segmented control with a sliding active pill.
//
// `options` may be an array of plain strings (the label and the value) or
// objects ({ value, label }). The active background is a single NoxMotion
// pill that slides between segments instead of every segment repainting.

FocusScope {
    id: root

    property var options: []
    property string current: ""
    property string accessibleName: "Segmented control"
    signal selected(string value)

    readonly property int count: root.options ? root.options.length : 0
    readonly property int inset: Theme.Tokens.scaled(3)
    readonly property int spacing: Theme.Tokens.scaled(2)
    readonly property int cellHeight: Theme.Tokens.scaled(26)
    readonly property int longestLabel: {
        var n = 0;
        for (var i = 0; i < root.count; i++) {
            var label = root.labelFor(i);
            if (label.length > n) n = label.length;
        }
        return n;
    }
    // The labels are short (Liquid/Frosted/Solid, Dark/Light/OLED, Matugen
    // variants), so a bounded estimate keeps every cell uniform and the pill
    // geometry deterministic without an extra layout pass.
    readonly property int cellWidth: Theme.Tokens.scaled(Math.max(58, root.longestLabel * 7 + 22))
    readonly property int activeIndex: {
        for (var i = 0; i < root.count; i++)
            if (root.valueFor(i) === root.current) return i;
        return 0;
    }
    implicitWidth: root.count * root.cellWidth + Math.max(0, root.count - 1) * root.spacing + root.inset * 2
    implicitHeight: root.cellHeight + root.inset * 2

    function valueFor(index) {
        var o = root.options && root.options[index];
        if (o === undefined || o === null) return "";
        return typeof o === "object" ? String(o.value !== undefined ? o.value : o.id !== undefined ? o.id : "") : String(o);
    }
    function labelFor(index) {
        var o = root.options && root.options[index];
        if (o === undefined || o === null) return "";
        return typeof o === "object" ? String(o.label !== undefined ? o.label : root.valueFor(index)) : String(o);
    }
    function choose(index) {
        if (index < 0 || index >= root.count) return;
        var value = root.valueFor(index);
        if (value === root.current) return;
        root.selected(value);
    }

    Rectangle {
        anchors.fill: parent
        radius: Theme.Tokens.radiusPill
        color: Theme.Tokens.surfaceSurface2
        border.color: Theme.Tokens.outlineSubtle
        border.width: 1
    }

    NoxMotion {
        anchors.fill: parent
        itemCount: root.count
        activeIndex: root.activeIndex
        itemWidth: root.cellWidth
        itemHeight: root.cellHeight
        itemSpacing: root.spacing
        inset: root.inset
        pillColor: Theme.Tokens.tonalPrimaryContainer
        pillBorderColor: Theme.Tokens.tonalPrimary
    }

    RowLayout {
        x: root.inset
        y: root.inset
        spacing: root.spacing
        Repeater {
            model: root.options
            delegate: Rectangle {
                required property int index
                readonly property bool selected: index === root.activeIndex
                width: root.cellWidth
                height: root.cellHeight
                radius: Theme.Tokens.radiusPill
                color: "transparent"
                activeFocusOnTab: true
                Accessible.role: Accessible.Button
                Accessible.name: root.accessibleName + ": " + root.labelFor(index)
                Accessible.description: selected ? "Selected" : ""

                Text {
                    anchors.centerIn: parent
                    text: root.labelFor(index)
                    color: parent.selected ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                    font.family: Theme.Tokens.typographyFontFamily
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.bold: parent.selected
                    elide: Text.ElideRight
                    width: Math.min(implicitWidth, parent.width - Theme.Tokens.scaled(8))
                    horizontalAlignment: Text.AlignHCenter
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                TapHandler {
                    onTapped: {
                        parent.forceActiveFocus();
                        root.choose(index);
                    }
                }
                Keys.onReturnPressed: root.choose(index)
                Keys.onSpacePressed: root.choose(index)
                Keys.onLeftPressed: root.choose(Math.max(0, index - 1))
                Keys.onRightPressed: root.choose(Math.min(root.count - 1, index + 1))
                NoxFocusRing { cornerRadius: Theme.Tokens.radiusPill }
            }
        }
    }
}
