import QtQuick
import QtQuick.Layouts
import "../../theme" as Theme
import "../../components" as Components

// ControlTabBar — the sliding-pill tab strip above the control centre.
//
// Seven fixed-width cells share one NoxMotion pill that slides between tabs,
// so switching tabs reads as one continuous movement instead of seven
// independent repaints. The strip scrolls horizontally when the panel is
// narrow (the default Quick Settings width).
Flickable {
    required property var host
    id: tabScroller
    visible: true
    Layout.fillWidth: true
    Layout.preferredHeight: Theme.Tokens.scaled(36)
    clip: true
    contentWidth: tabRow.implicitWidth + tabScroller.inset * 2
    contentHeight: height
    interactive: contentWidth > width
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.HorizontalFlick

    readonly property int cellHeight: Theme.Tokens.scaled(30)
    readonly property int inset: Theme.Tokens.scaled(3)
    readonly property int spacing: Theme.Tokens.scaled(2)
    readonly property var tabLabels: ["Quick", "Audio", "Network", "Bluetooth", "System", "Input", "Power"]
    readonly property int longestLabel: {
        var n = 0;
        for (var i = 0; i < tabScroller.tabLabels.length; i++) {
            var label = tabScroller.tabLabels[i];
            if (label.length > n) n = label.length;
        }
        return n;
    }
    // Uniform cells sized for the longest explicit label so "Bluetooth" is not
    // elided and the sliding pill geometry stays deterministic.
    readonly property int cellWidth: Theme.Tokens.scaled(Math.max(58, tabScroller.longestLabel * 7 + 22))

    function ensureVisible(index) {
        if (!tabScroller.interactive || index < 0 || index >= tabScroller.tabLabels.length) return;
        var cellX = tabScroller.inset + index * (tabScroller.cellWidth + tabScroller.spacing);
        var margin = Theme.Tokens.scaled(8);
        var maxX = Math.max(0, tabScroller.contentWidth - tabScroller.width);
        if (cellX < tabScroller.contentX)
            tabScroller.contentX = Math.max(0, Math.min(maxX, cellX - margin));
        else if (cellX + tabScroller.cellWidth > tabScroller.contentX + tabScroller.width)
            tabScroller.contentX = Math.max(0, Math.min(maxX, cellX + tabScroller.cellWidth - tabScroller.width + margin));
    }

    function selectTab(index, moveFocus) {
        var next = Math.max(0, Math.min(tabScroller.tabLabels.length - 1, index));
        tabScroller.host.state.activeTab = next;
        tabScroller.ensureVisible(next);
        if (moveFocus) {
            var item = tabRepeater.itemAt(next);
            if (item) item.forceActiveFocus();
        }
    }

    Component.onCompleted: tabScroller.ensureVisible(tabScroller.host.state.activeTab)
    onWidthChanged: tabScroller.ensureVisible(tabScroller.host.state.activeTab)

    Connections {
        target: tabScroller.host.state
        function onActiveTabChanged() {
            tabScroller.ensureVisible(tabScroller.host.state.activeTab);
        }
    }

    WheelHandler {
        enabled: tabScroller.interactive
        onWheel: function(event) {
            var delta = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
            var maxX = Math.max(0, tabScroller.contentWidth - tabScroller.width);
            tabScroller.contentX = Math.max(0, Math.min(maxX, tabScroller.contentX - delta));
            event.accepted = true;
        }
    }

    Rectangle {
        width: tabScroller.contentWidth
        height: tabScroller.height
        radius: Theme.Tokens.radiusPill
        color: Theme.Tokens.surfaceSurface2
        border.color: Theme.Tokens.outlineSubtle
        border.width: 1
    }

    Components.NoxMotion {
        x: 0
        y: 0
        itemCount: tabScroller.tabLabels.length
        activeIndex: host.state.activeTab
        itemWidth: tabScroller.cellWidth
        itemHeight: tabScroller.cellHeight
        itemSpacing: tabScroller.spacing
        inset: tabScroller.inset
        pillColor: Theme.Tokens.tonalPrimaryContainer
        pillBorderColor: Theme.Tokens.tonalPrimary
    }

    Row {
        id: tabRow
        x: tabScroller.inset
        y: tabScroller.inset
        spacing: tabScroller.spacing
        Repeater {
            id: tabRepeater
            model: tabScroller.tabLabels
            delegate: Rectangle {
                required property int index
                required property string modelData
                readonly property bool selected: tabScroller.host.state.activeTab === index
                width: tabScroller.cellWidth
                height: tabScroller.cellHeight
                radius: Theme.Tokens.radiusPill
                color: "transparent"
                activeFocusOnTab: true
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData + " tab"
                Accessible.description: selected ? "Selected" : ""
                Accessible.selected: selected
                Accessible.focused: activeFocus
                Text {
                    anchors.centerIn: parent
                    width: Math.min(implicitWidth, parent.width - Theme.Tokens.scaled(8))
                    text: modelData
                    color: parent.selected
                        ? Theme.Tokens.tonalOnPrimaryContainer : Theme.Tokens.textSecondary
                    font.pixelSize: Theme.Tokens.typographyLabelSmall
                    font.family: Theme.Tokens.typographyFontFamily
                    font.bold: parent.selected
                    elide: Text.ElideRight
                }
                TapHandler {
                    onTapped: tabScroller.selectTab(index, true)
                }
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                Keys.onReturnPressed: tabScroller.selectTab(index, true)
                Keys.onEnterPressed: tabScroller.selectTab(index, true)
                Keys.onSpacePressed: tabScroller.selectTab(index, true)
                Keys.onLeftPressed: tabScroller.selectTab(index - 1, true)
                Keys.onRightPressed: tabScroller.selectTab(index + 1, true)
                Keys.onPressed: function(event) {
                    if (event.key === Qt.Key_Home) tabScroller.selectTab(0, true);
                    else if (event.key === Qt.Key_End) tabScroller.selectTab(tabScroller.tabLabels.length - 1, true);
                    else return;
                    event.accepted = true;
                }
                Components.NoxFocusRing { cornerRadius: Theme.Tokens.radiusPill }
            }
        }
    }
}
